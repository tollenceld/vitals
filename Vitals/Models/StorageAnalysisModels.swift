import Foundation
import Darwin

nonisolated struct StorageItem: Identifiable, Hashable, Sendable {
    let url: URL
    let isDirectory: Bool
    let isPackage: Bool
    let isSymbolicLink: Bool
    let identity: StorageFileIdentity
    var size: Int64
    var isIncomplete = false
    var omittedFileCount = 0

    var id: URL { url }
    var name: String { omittedFileCount > 0 ? "其他文件（\(omittedFileCount) 项）" : url.lastPathComponent }
    var canBrowse: Bool { isDirectory && !isSymbolicLink && !isPackage }
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    var symbol: String {
        if isSymbolicLink { return "link" }
        if isPackage { return "shippingbox" }
        return isDirectory ? "folder.fill" : "doc"
    }
}

nonisolated struct StorageFileIdentity: Hashable, Sendable {
    let device: UInt64
    let inode: UInt64
    let modifiedAt: Date
}

nonisolated struct StorageScanSnapshot: Sendable {
    let root: URL
    let items: [URL: StorageItem]
    let totalSize: Int64
    let skippedCount: Int
    let reachedLimit: Bool
    let scannedAt: Date
    let unreadablePaths: [URL]
    let inspectedCount: Int
    let volumeCapacity: StorageCapacity?

    private let childrenByDirectory: [URL: [StorageItem]]
    private let largeFiles: [StorageItem]

    init(root: URL, items: [URL: StorageItem], totalSize: Int64, skippedCount: Int, reachedLimit: Bool, scannedAt: Date, unreadablePaths: [URL] = [], inspectedCount: Int? = nil, volumeCapacity: StorageCapacity? = nil) {
        self.root = root
        self.items = items
        self.totalSize = totalSize
        self.skippedCount = skippedCount
        self.reachedLimit = reachedLimit
        self.volumeCapacity = volumeCapacity
        self.inspectedCount = inspectedCount ?? items.count
        self.unreadablePaths = unreadablePaths
        self.scannedAt = scannedAt
        childrenByDirectory = Dictionary(grouping: items.values, by: { $0.url.deletingLastPathComponent() })
            .mapValues(Self.sorted)
        let packages = Set(items.values.filter(\.isPackage).map(\.url))
        largeFiles = Array(Self.sorted(items.values.filter { item in
            guard item.omittedFileCount == 0, !item.isDirectory || item.isPackage else { return false }
            var parent = item.url.deletingLastPathComponent()
            while parent != root && parent.path != "/" {
                if packages.contains(parent) { return false }
                parent.deleteLastPathComponent()
            }
            return !item.isSymbolicLink
        }).prefix(300))
    }

    var isIncomplete: Bool { skippedCount > 0 || reachedLimit }

    func children(of directory: URL) -> [StorageItem] {
        childrenByDirectory[directory] ?? []
    }

    func largestFiles(limit: Int = 300) -> [StorageItem] {
        Array(largeFiles.prefix(max(0, limit)))
    }

    static func sorted(_ items: some Sequence<StorageItem>) -> [StorageItem] {
        items.sorted {
            if $0.size != $1.size { return $0.size > $1.size }
            return $0.url.path < $1.url.path
        }
    }

    // Selecting a parent and its descendants must count and trash only once.
    static func compactSelection(_ items: [StorageItem]) -> [StorageItem] {
        let ordered = items.sorted { $0.url.pathComponents.count < $1.url.pathComponents.count }
        var result: [StorageItem] = []
        for item in ordered {
            if !result.contains(where: { item.url == $0.url || StoragePath.isDescendant(item.url, of: $0.url) }) {
                result.append(item)
            }
        }
        return sorted(result)
    }
}

nonisolated enum StoragePath {
    // FileManager's home can be the sandbox container. Resolve the actual
    // user's home for picker shortcuts and protection of standard folders.
    static let userHomeDirectory: URL = {
        var record = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 16_384)
        return buffer.withUnsafeMutableBufferPointer { bytes in
            guard getpwuid_r(getuid(), &record, bytes.baseAddress, bytes.count, &result) == 0,
                  result != nil, let path = record.pw_dir else {
                return FileManager.default.homeDirectoryForCurrentUser
            }
            return URL(fileURLWithPath: String(cString: path), isDirectory: true)
        }
    }()

    static func isDescendant(_ url: URL, of parent: URL) -> Bool {
        let childParts = url.standardizedFileURL.pathComponents
        let parentParts = parent.standardizedFileURL.pathComponents
        return childParts.count > parentParts.count && childParts.starts(with: parentParts)
    }

    static func canTrash(_ item: StorageItem, root: URL, home: URL = StoragePath.userHomeDirectory) -> Bool {
        guard isDescendant(item.url, of: root), !item.isSymbolicLink, item.omittedFileCount == 0 else { return false }
        let path = item.url.standardizedFileURL.path
        let protected = ["/.nofollow", "/.resolve", "/.vol", "/System", "/Library", "/usr", "/bin", "/sbin", "/private", "/dev", "/etc", "/var", "/Volumes"]
        if protected.contains(where: { path == $0 || (path.hasPrefix($0 + "/") && $0 != "/Volumes") }) { return false }
        // Permit individual personal files, but not removal of whole standard folders.
        let homeFolders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Library", ".Trash"]
        if item.url == home || homeFolders.contains(where: { item.url == home.appendingPathComponent($0) }) { return false }
        if path == "/Applications" || path == "/Users" { return false }
        let appURL = Bundle.main.bundleURL
        if item.url == appURL || isDescendant(appURL, of: item.url) { return false }
        return true
    }
}

nonisolated struct StorageMapSegment: Identifiable, Sendable {
    let item: StorageItem
    let startAngle: Double
    let endAngle: Double
    let depth: Int
    let colorIndex: Int
    var id: URL { item.url }

    static func build(snapshot: StorageScanSnapshot, directory: URL) -> [StorageMapSegment] {
        var result: [StorageMapSegment] = []
        func appendChildren(of parent: URL, start: Double, sweep: Double, depth: Int, color: Int?) {
            guard depth < 5, result.count < 1600 else { return }
            let children = snapshot.children(of: parent)
            let total = children.reduce(Int64(0)) { $0 + $1.size }
            guard total > 0 else { return }
            var angle = start
            for (index, item) in children.enumerated() {
                let span = sweep * Double(item.size) / Double(total)
                defer { angle += span }
                guard span > 0.004, result.count < 1600 else { continue }
                let family = color ?? index
                result.append(StorageMapSegment(item: item, startAngle: angle, endAngle: angle + span,
                                                depth: depth, colorIndex: family))
                if item.canBrowse { appendChildren(of: item.url, start: angle, sweep: span, depth: depth + 1, color: family) }
            }
        }
        appendChildren(of: directory, start: -Double.pi / 2, sweep: Double.pi * 2, depth: 0, color: nil)
        return result
    }
}
