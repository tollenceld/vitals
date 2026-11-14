import AppKit
import SwiftUI

struct StorageAnalysisView: View {
    @ObservedObject var store: StorageAnalysisStore
    @State private var cleanupReview: StorageCleanupReview?
    @State private var showingScanIssues = false
    @State private var showingCollector = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if store.snapshot != nil || store.isScanning {
                summary
                navigation
                browser
                selectionActions
            } else {
                emptyState
            }
            if let notice = store.notice {
                Text(notice).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("storage.notice")
            }
            if store.snapshot?.isIncomplete == true {
                HStack {
                    Label("部分内容未统计，标有 + 的目录尚不完整。", systemImage: "exclamationmark.circle")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button("查看原因…") { showingScanIssues = true }.controlSize(.small)
                }
            }
            Divider()
            collector
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 16)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .sheet(item: $cleanupReview) { review in
            StorageCleanupReviewView(review: review) { store.cleanCollector(reviewedItems: review.items) }
        }
        .sheet(isPresented: $showingScanIssues) { scanIssues }
        .onDisappear { store.cancelScan() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if (notification.object as? NSWindow)?.title == "Vitals 设置" { store.cancelScan() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("存储分析").font(.system(size: 23, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(store.snapshot == nil ? "选择文件夹…" : "更换位置…") { store.chooseFolder() }
                    .disabled(store.isCleaning || store.isScanning)
                    .accessibilityIdentifier("storage.chooseFolder")
            }
            Text("按文件夹查看大小，核对后将不需要的项目移到废纸篓。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private var summary: some View {
        HStack(alignment: .center, spacing: 20) {
            measurement("所选范围已统计", value: store.snapshot.map { $0.totalSize == 0 && $0.isIncomplete ? "暂无可用结果" : size($0.totalSize) } ?? "统计中…")
            Divider().frame(height: 28)
            measurement("已检查项目", value: store.scannedCount.formatted())
            Spacer(minLength: 0)
            if let capacity = store.snapshot?.volumeCapacity {
                measurement("所在磁盘可用", value: size(Int64(capacity.available)))
                    .help("包含 macOS 估计可回收的空间；文件大小统计不等于可释放空间。")
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("storage.summary")
    }

    private func measurement(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 16, weight: .medium)).monospacedDigit()
        }
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { store.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(store.directory == nil || store.directory == store.snapshot?.root || store.isCleaning)
                    .help("返回上一层").accessibilityIdentifier("storage.goBack")
                Menu {
                    ForEach(store.breadcrumbs, id: \.self) { url in
                        Button(url.lastPathComponent.isEmpty ? "/" : url.lastPathComponent) { store.navigate(to: url) }
                    }
                } label: {
                    Label(store.directory?.lastPathComponent ?? store.activeRoot.lastPathComponent, systemImage: "folder")
                        .lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: 220, alignment: .leading)
                .help((store.directory ?? store.activeRoot).path)
                Spacer(minLength: 4)
                if store.isScanning {
                    ProgressView().controlSize(.mini)
                    Text("扫描中").font(.system(size: 11)).foregroundStyle(.secondary)
                    Button("停止") { store.cancelScan() }.accessibilityIdentifier("storage.stop")
                } else {
                    Button("重新扫描", systemImage: "arrow.clockwise") { store.scan(root: store.activeRoot) }
                        .disabled(store.isCleaning)
                        .accessibilityIdentifier("storage.rescan")
                }
            }
            .controlSize(.small)
            if store.isScanning {
                Text(store.scanningPath).font(.system(size: 10)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            HStack(spacing: 10) {
                Picker("浏览方式", selection: $store.mode) {
                    Text("文件夹").tag(StorageBrowserMode.folders)
                    Text("大文件").tag(StorageBrowserMode.largestFiles)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 170)
                TextField("搜索当前列表", text: $store.search)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("storage.search")
            }
            .disabled(store.isCleaning)
        }
    }

    private var browser: some View {
        Table(store.rows, selection: $store.selection) {
            TableColumn("名称") { item in
                HStack(spacing: 7) {
                    Image(systemName: item.symbol).foregroundStyle(.secondary).frame(width: 16)
                    if item.canBrowse {
                        Button(item.name) { store.browse(item) }.buttonStyle(.plain)
                            .accessibilityLabel("打开文件夹 \(item.name)")
                    } else {
                        Text(item.name)
                    }
                }
                .lineLimit(1).truncationMode(.middle).help(item.url.path)
            }
            .width(min: 160, ideal: 280)
            TableColumn("大小") { item in
                Text(item.formattedSize + (item.isIncomplete ? " +" : ""))
                    .monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }.width(90)
            TableColumn("占比") { item in
                Text(share(of: item)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }.width(48)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .overlay {
            if store.rows.isEmpty {
                Text(store.isScanning ? "正在整理列表…" : store.search.isEmpty ? "此范围内没有可列出的项目" : "已索引列表中没有匹配项")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .allowsHitTesting(false)
            }
        }
        .frame(minHeight: 100, maxHeight: .infinity)
        .disabled(store.isCleaning)
        .accessibilityIdentifier("storage.fileTable")
        .onChange(of: store.mode) { _, _ in store.selection.removeAll(); store.search = "" }
    }

    private var selectedItems: [StorageItem] {
        store.selection.compactMap { store.snapshot?.items[$0] }
    }

    private var selectionActions: some View {
        HStack {
            Text(store.selection.isEmpty ? "选择项目后可加入待清理。" : "已选择 \(store.selection.count) 项")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            if let item = selectedItems.first, selectedItems.count == 1 {
                if item.canBrowse {
                    Button("打开文件夹") { store.browse(item) }
                        .disabled(store.isCleaning)
                        .accessibilityIdentifier("storage.openSelectedFolder")
                }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.omittedFileCount > 0 ? item.url.deletingLastPathComponent() : item.url]) }
                    .disabled(store.isCleaning)
            }
            Button("加入待清理") { selectedItems.forEach(store.collect) }
                .disabled(selectedItems.isEmpty || !selectedItems.allSatisfy(canCollect))
                .accessibilityIdentifier("storage.addSelection")
        }
        .controlSize(.small)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("选择要分析的文件夹", systemImage: "folder.badge.magnifyingglass")
                .font(.system(size: 15, weight: .medium))
            Text("使用系统选择器授权一个位置。扫描可随时停止，只读取文件元数据，不会自动删除内容。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("文件大小与磁盘实际占用可能不同，尤其是云端文件、共享块与稀疏文件。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("storage.emptyState")
    }

    private var collector: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Label(store.collector.isEmpty ? "待清理项目" : "待清理 \(store.collector.count) 项 · \(size(store.collectorSize))", systemImage: "tray")
                    .font(.system(size: 12))
                Spacer()
                Button("查看…") { showingCollector = true }.disabled(store.collector.isEmpty || store.isCleaning)
                    .popover(isPresented: $showingCollector) { collectorContents }
                Button(store.isCleaning ? "正在校验与移动…" : "检查清理…") {
                    cleanupReview = StorageCleanupReview(items: store.collector, totalSize: store.collectorSize)
                }
                .disabled(!store.canCleanCollector)
                .accessibilityIdentifier("storage.reviewCleanup")
            }
            Text("仅移到废纸篓，可手动恢复；不会自动清空。目录校验未通过时不执行移动。")
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .controlSize(.small)
        .dropDestination(for: String.self) { values, _ in
            guard !store.isCleaning, !store.isScanning else { return false }
            let items = values.compactMap { URL(string: $0) }.compactMap { store.snapshot?.items[$0] }.filter(canCollect)
            items.forEach(store.collect)
            return !items.isEmpty
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("storage.collector")
    }

    private var collectorContents: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("待清理项目").font(.headline)
            List(store.collector) { item in
                HStack {
                    VStack(alignment: .leading) {
                        Text(item.name).lineLimit(1)
                        Text(item.formattedSize).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { store.removeFromCollector(item.url) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help("从待清理中移除 \(item.name)")
                }
            }
            .frame(height: 200)
        }.padding(16).frame(width: 340)
    }

    private var scanIssues: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("扫描范围与访问限制").font(.title2)
            Text("仅统计已授权且可读取的内容。未读取区域不会被当作零占用，也不能作为完整目录清理。")
            if store.snapshot?.reachedLimit == true { Text("已达到本轮扫描上限，请选择更小的文件夹重新扫描。") }
            Text("关闭此页后，可使用“更换位置”通过系统选择器重新授权。只申请所选位置的访问权限；部分受保护区域仍可能无法读取。")
                .font(.callout).foregroundStyle(.secondary)
            List(store.snapshot?.unreadablePaths ?? [], id: \.self) { url in
                Text(url.path).font(.caption).textSelection(.enabled)
            }.frame(height: 180)
            HStack { Spacer(); Button("完成") { showingScanIssues = false } }
        }.padding(24).frame(width: 500)
    }

    private func canCollect(_ item: StorageItem) -> Bool {
        guard let snapshot = store.snapshot else { return false }
        return !store.isScanning && !store.isCleaning && StoragePath.canTrash(item, root: snapshot.root)
            && !(item.isDirectory && item.isIncomplete)
    }

    private func share(of item: StorageItem) -> String {
        guard let snapshot = store.snapshot else { return "—" }
        let total = store.mode == .largestFiles ? snapshot.totalSize
            : (store.directory == snapshot.root ? snapshot.totalSize : snapshot.items[store.directory ?? snapshot.root]?.size ?? 0)
        guard total > 0 else { return "0%" }
        let fraction = Double(item.size) / Double(total)
        if fraction > 0 && fraction < 0.01 { return "<1%" }
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
struct StorageCleanupReview: Identifiable {
    let id = UUID()
    let items: [StorageItem]
    let totalSize: Int64
}

struct StorageCleanupReviewView: View {
    let review: StorageCleanupReview
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("将这些项目移到废纸篓？", systemImage: "trash").font(.title2.bold())
            Text("\(review.items.count) 项 · \(ByteCountFormatter.string(fromByteCount: review.totalSize, countStyle: .file))").font(.headline)
            List(review.items) { item in
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Text(item.name); Spacer(); Text(item.formattedSize + (item.isIncomplete ? " +" : "")).foregroundStyle(.secondary) }
                    Text(item.url.path).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }.frame(height: 220)
            Text("你可以从废纸篓恢复这些项目。移动后不会立即释放空间，此操作不会清空废纸篓。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("移到废纸篓", role: .destructive) { dismiss(); confirm() }
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 520)
    }
}
