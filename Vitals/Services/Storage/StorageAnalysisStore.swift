import AppKit
import Combine
import Foundation

@MainActor
final class StorageAnalysisStore: ObservableObject {
    @Published private(set) var snapshot: StorageScanSnapshot?
    @Published private(set) var isScanning = false
    @Published private(set) var isCleaning = false
    @Published private(set) var notice: String?
    @Published private(set) var lastTrashResult: StorageTrashResult?
    @Published private(set) var activeRoot = StoragePath.userHomeDirectory
    @Published private(set) var scannedCount = 0
    @Published private(set) var scanningPath = ""
    @Published var directory: URL?
    @Published var selection = Set<URL>()
    @Published var mode: StorageBrowserMode = .folders
    @Published var search = ""
    @Published private(set) var collector: [StorageItem] = []

    var focusedItem: StorageItem? {
        guard let snapshot else { return nil }
        return snapshot.items[selection.first ?? snapshot.root]
    }
    var collectorSize: Int64 { collector.reduce(0) { $0 + $1.size } }
    var canCleanCollector: Bool {
        guard let snapshot, !isScanning, !isCleaning, !collector.isEmpty else { return false }
        return collector.allSatisfy { StoragePath.canTrash($0, root: snapshot.root) && !($0.isDirectory && $0.isIncomplete) }
    }

    func collect(_ item: StorageItem) {
        guard let snapshot, !isScanning, !isCleaning, StoragePath.canTrash(item, root: snapshot.root), !(item.isDirectory && item.isIncomplete) else { return }
        collector = StorageScanSnapshot.compactSelection(collector.filter { $0.url != item.url } + [item])
    }
    func removeFromCollector(_ url: URL) { collector.removeAll { $0.url == url } }
    func navigate(to url: URL) {
        guard let snapshot, url == snapshot.root || snapshot.items[url]?.canBrowse == true else { return }
        directory = url
        selection.removeAll()
        search = ""
        mode = .folders
    }
    func scanCurrentFolder() {
        guard let directory else { return }
        scan(root: directory)
    }

    func chooseLocation(_ url: URL) { chooseFolder(startingAt: url) }

    private var scanTask: Task<Void, Never>?
    private var scanWorker: Task<StorageScanSnapshot, Error>?
    private var requestID = UUID()
    private var authorizedRoot: URL?
    private let scanner = StorageScanWorker()
    private var folderPanel: NSOpenPanel?

    var breadcrumbs: [URL] {
        guard let snapshot, let directory else { return [] }
        var result = [snapshot.root]
        var url = snapshot.root
        for component in directory.pathComponents.dropFirst(snapshot.root.pathComponents.count) {
            url.appendPathComponent(component, isDirectory: true)
            result.append(url)
        }
        return result
    }

    deinit {
        authorizedRoot?.stopAccessingSecurityScopedResource()
        scanWorker?.cancel()
        scanTask?.cancel()
    }

    var rows: [StorageItem] {
        guard let snapshot else { return [] }
        let candidates = mode == .largestFiles ? snapshot.largestFiles() : snapshot.children(of: directory ?? snapshot.root)
        guard !search.isEmpty else { return candidates }
        return candidates.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    func chooseFolder(startingAt url: URL? = nil) {
        guard !isCleaning, folderPanel == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "选择要分析的文件夹"
        panel.message = "仅分析所选范围。扫描不会读取文件内容或自动清理。"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = url ?? snapshot?.root ?? StoragePath.userHomeDirectory
        folderPanel = panel
        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            self.folderPanel = nil
            guard response == .OK, let root = panel.url else { return }
            let access = root.startAccessingSecurityScopedResource()
            self.cancelScan()
            self.authorizedRoot?.stopAccessingSecurityScopedResource()
            self.authorizedRoot = access ? root : nil
            self.scan(root: root)
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: completion) }
        else { panel.begin(completionHandler: completion) }
    }

    func scan(root: URL) {
        guard !isCleaning else { return }
        cancelScan()
        let id = UUID()
        requestID = id
        isScanning = true
        notice = nil
        selection.removeAll()
        collector = []
        if snapshot?.root != root { snapshot = nil; directory = nil }
        activeRoot = root
        scannedCount = 0
        scanningPath = root.path
        let publish: @Sendable (StorageScanProgress) -> Void = { [weak self] update in
            Task { @MainActor [weak self] in
                guard let self, self.requestID == id, self.isScanning else { return }
                self.scannedCount = update.count
                self.scanningPath = update.path
                if let preview = update.preview {
                    self.snapshot = preview
                    if self.directory == nil { self.directory = preview.root }
                }
            }
        }
        let scanner = scanner
        let worker = Task.detached(priority: .utility) {
            try await scanner.scan(root: root, progress: publish)
        }
        scanWorker = worker
        scanTask = Task { [weak self] in
            do {
                let result = try await worker.value
                guard let self, requestID == id, !Task.isCancelled else { return }
                snapshot = result
                scannedCount = result.inspectedCount
                if directory == nil || (directory != result.root && result.items[directory!] == nil) { directory = result.root }
                isScanning = false
                scanWorker = nil
                scanTask = nil
            } catch {
                guard let self, requestID == id, !Task.isCancelled else { return }
                isScanning = false
                scanWorker = nil
                scanTask = nil
                if !(error is CancellationError) { notice = error.localizedDescription }
            }
        }
    }

    func cancelScan() {
        if isScanning { notice = "扫描已停止。当前结果可能不完整，可重新扫描所选文件夹。" }
        requestID = UUID()
        scanWorker?.cancel()
        scanTask?.cancel()
        scanWorker = nil
        scanTask = nil
        isScanning = false
    }

    func browse(_ item: StorageItem) {
        guard item.canBrowse else { return }
        directory = item.url
        mode = .folders
        search = ""
        selection.removeAll()
    }

    func goBack() {
        guard let snapshot, let directory, directory != snapshot.root else { return }
        self.directory = directory.deletingLastPathComponent()
        selection.removeAll()
        search = ""
        mode = .folders
    }

    func cleanCollector(reviewedItems: [StorageItem]) {
        guard canCleanCollector, let snapshot, !reviewedItems.isEmpty, reviewedItems == collector else { return }
        let items = reviewedItems
        isCleaning = true
        notice = nil
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                StorageAnalysisService.trash(items, root: snapshot.root)
            }.value
            guard let self else { return }
            isCleaning = false
            lastTrashResult = result
            selection.removeAll()
            collector.removeAll { result.moved.contains($0.url) }
            let message = "已将 \(result.moved.count) 项移到废纸篓。" + (result.failures.isEmpty ? "" : "\n" + result.failures.prefix(5).joined(separator: "\n"))
            scan(root: snapshot.root)
            notice = message
        }
    }
}

nonisolated enum StorageBrowserMode: String, CaseIterable, Identifiable {
    case folders = "文件夹浏览"
    case largestFiles = "大文件"
    var id: String { rawValue }
}

// Repeated scan requests share one executor. A cancelled scan cannot leave
// unbounded concurrent filesystem workers running while a new location loads.
private actor StorageScanWorker {
    func scan(root: URL, progress: @escaping @Sendable (StorageScanProgress) -> Void) throws -> StorageScanSnapshot {
        try StorageAnalysisService.scan(root: root, progress: progress)
    }
}
