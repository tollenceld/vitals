import AppKit
import SwiftUI

struct StorageAnalysisView: View {
    @ObservedObject var store: StorageAnalysisStore
    @State private var cleanupReview: StorageCleanupReview?
    @State private var showingScanIssues = false
    @State private var collectorExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            navigation
            workspace
            collector
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 860, minHeight: 580)
        .sheet(item: $cleanupReview) { review in
            StorageCleanupReviewView(review: review) { store.cleanCollector(reviewedItems: review.items) }
        }
        .sheet(isPresented: $showingScanIssues) {
            VStack(alignment: .leading, spacing: 16) {
                Text("扫描范围与访问限制").font(.title2)
                Text("仅统计可读取的文件。系统快照、可回收空间和无权限区域不按普通文件估算；空间图不代表整块磁盘的物理占用。")
                if store.snapshot?.reachedLimit == true { Text("已达到本轮扫描上限。进入目标文件夹后重新扫描，可缩小范围并补全结果。") }
#if DIRECT_DISTRIBUTION
                Text("受保护的目录可以重新选择以授权访问。部分系统内容需要你在系统设置中授予 Vitals 完全磁盘访问权限，再重新扫描。")
#else
                Text("请选择并授权要分析的文件夹。App Store 版仅统计沙盒权限允许访问的内容。")
#endif
                List(store.snapshot?.unreadablePaths ?? [], id: \.self) { url in
                    Text(url.path).font(.caption).textSelection(.enabled)
                }.frame(height: 230)
                HStack {
                    Button("授权当前文件夹…") { showingScanIssues = false; store.chooseFolder(startingAt: store.directory ?? store.activeRoot) }
                    Spacer()
                    Button("完成") { showingScanIssues = false }
                }
            }.padding(24).frame(width: 620)
        }
    }

    private var navigation: some View {
        HStack(spacing: 10) {
            Button { store.goBack() } label: { Image(systemName: "chevron.left") }
                .disabled(store.directory == nil || store.directory == store.snapshot?.root)
                .help("返回上一层")
            Menu {
                ForEach(StorageLocation.available()) { location in
                    Button(location.title) { store.chooseLocation(location.url) }
                }
            } label: { Label("扫描位置", systemImage: "internaldrive") }
                .accessibilityIdentifier("storage.locations")
            if let snapshot = store.snapshot {
                ForEach(Array(store.breadcrumbs.suffix(4)), id: \.self) { url in
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    Button(url == snapshot.root && url.path == "/" ? "Macintosh HD" : url.lastPathComponent) { store.navigate(to: url) }
                        .lineLimit(1)
                }
            }
            Spacer()
            if store.isScanning {
                ProgressView().controlSize(.small)
                Text("正在扫描…").font(.caption).foregroundStyle(.secondary)
                Button("停止") { store.cancelScan() }
            } else if let root = store.snapshot?.root {
                Button { store.scan(root: root) } label: { Image(systemName: "arrow.clockwise") }
                    .help("重新扫描")
            }
            Button("其他位置…") { store.chooseFolder() }
                .accessibilityIdentifier("storage.chooseFolder")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24).padding(.vertical, 18)
        .disabled(store.isCleaning)
    }

    private var workspace: some View {
        HStack(alignment: .top, spacing: 12) {
            StorageSunburstView(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
            details.frame(width: 330).padding(.trailing, 28).padding(.top, 28)
        }
        .disabled(store.isCleaning)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 16) {
            if store.isScanning {
                ProgressView().controlSize(.small)
                Text("已检查 \(store.scannedCount.formatted()) 项").font(.headline)
                Text(store.scanningPath).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                Text("空间图随扫描更新，完成后可清理。").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(store.directory?.path == "/" || store.directory == nil ? "Macintosh HD" : store.directory!.lastPathComponent)
                    .font(.title2).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(currentSize).font(.title2).monospacedDigit()
            }
            if let capacity = store.snapshot?.volumeCapacity {
                Text("磁盘可用 \(ByteCountFormatter.string(fromByteCount: Int64(capacity.available), countStyle: .file)) · 空闲 \(ByteCountFormatter.string(fromByteCount: Int64(capacity.free), countStyle: .file))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("视图", selection: $store.mode) {
                Text("空间分布").tag(StorageBrowserMode.folders)
                Text("大文件").tag(StorageBrowserMode.largestFiles)
            }.pickerStyle(.segmented)
            TextField("查找项目", text: $store.search).textFieldStyle(.plain)
                .padding(9).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(store.rows) { item in
                        itemRow(item)
                    }
                }
            }
            .accessibilityIdentifier("storage.fileTable")
            .onChange(of: store.mode) { _, _ in store.selection.removeAll(); store.search = "" }
            if let item = store.focusedItem {
                Divider()
                Text(item.name).font(.headline).lineLimit(1)
                Text(item.url.path).font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                HStack {
                    if item.canBrowse { Button("打开文件夹") { store.browse(item) } }
                    else { Button("定位文件夹") { store.navigate(to: item.url.deletingLastPathComponent()) } }
                    Spacer()
                    Button("加入待清理") { store.collect(item) }
                        .disabled(!canCollect(item))
                }.font(.callout)
            }
            if store.snapshot?.isIncomplete == true {
                Text("部分扫描 · 未读取 \(store.snapshot?.skippedCount ?? 0) 处，大小带 + 表示未完整统计。")
                    .font(.caption).foregroundStyle(.orange)
                HStack {
                    Button("扫描此文件夹") { store.scanCurrentFolder() }.disabled(store.isScanning)
                    Button("查看原因与授权") { showingScanIssues = true }
                }.font(.caption)
            }
            if let notice = store.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
                if store.snapshot == nil && !store.isScanning {
                    Button("重试扫描") { store.scan(root: store.activeRoot) }
                    Button("授权文件夹…") { store.chooseFolder(startingAt: store.activeRoot) }
                }
            }
            Text("大小按文件统计，与 APFS 实际占用可能不同。较小文件归入‘其他文件’，点击可单独分析。")
                .font(.caption).foregroundStyle(.tertiary)
        }.padding(.bottom, 16)
    }

    private func itemRow(_ item: StorageItem) -> some View {
        HStack(spacing: 9) {
            Circle().fill(StorageSunburstView.color(index: store.segments.first(where: { $0.id == item.id })?.colorIndex ?? 9))
                .frame(width: 8, height: 8)
            Button {
                store.selection = [item.url]
                if item.omittedFileCount > 0 { store.scan(root: item.url.deletingLastPathComponent()) }
                else if item.canBrowse { store.browse(item) }
            } label: {
                HStack {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(item.formattedSize + (item.isIncomplete ? " +" : "")).monospacedDigit().foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain)
            Button { store.collect(item) } label: { Image(systemName: "plus.circle") }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("加入待清理")
                .disabled(!canCollect(item))
        }
        .font(.system(size: 14)).padding(.vertical, 8).padding(.horizontal, 7)
        .background(store.hoveredURL == item.url || store.selection.contains(item.url) ? Color.primary.opacity(0.07) : .clear,
                    in: RoundedRectangle(cornerRadius: 7))
        .onHover { hovering in store.hoveredURL = hovering ? item.url : nil }
        .draggable(item.url.absoluteString)
    }

    private func canCollect(_ item: StorageItem) -> Bool {
        guard let snapshot = store.snapshot else { return false }
        return !store.isScanning && !store.isCleaning && StoragePath.canTrash(item, root: snapshot.root) && !(item.isDirectory && item.isIncomplete)
    }

    private var currentSize: String {
        let size = store.snapshot?.items[store.directory ?? URL(fileURLWithPath: "/")]?.size ?? store.snapshot?.totalSize ?? 0
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private var collector: some View {
        VStack(spacing: 0) {
            if collectorExpanded && !store.collector.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(store.collector) { item in
                            HStack {
                                Image(systemName: item.symbol)
                                VStack(alignment: .leading) {
                                    Text(item.name).lineLimit(1)
                                    Text(item.formattedSize).font(.caption).foregroundStyle(.secondary)
                                }
                                Button { store.removeFromCollector(item.url) } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.plain).foregroundStyle(.secondary)
                            }.padding(12).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }.padding(.horizontal, 24).padding(.top, 12)
                }.frame(height: 80)
            }
            HStack(spacing: 18) {
                Button { collectorExpanded.toggle() } label: {
                    Image(systemName: "circle.dotted.circle.fill")
                        .font(.system(size: 38)).foregroundStyle(store.collector.isEmpty ? Color.secondary : .accentColor)
                }.buttonStyle(.plain).help("查看待清理项目")
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.collector.isEmpty ? "将文件拖放到这里，或点击 + 加入待清理" : "待清理 \(store.collector.count) 项 · \(ByteCountFormatter.string(fromByteCount: store.collectorSize, countStyle: .file))")
                        .font(.callout).foregroundStyle(store.collector.isEmpty ? .secondary : .primary)
                    Text("清理会移到废纸篓；清空后才会释放空间。")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                Spacer()
                if !store.collector.isEmpty {
                    Button("查看项目") { collectorExpanded.toggle() }
                    Button(store.isCleaning ? "正在清理…" : "清理…") {
                        cleanupReview = StorageCleanupReview(items: store.collector, totalSize: store.collectorSize)
                    }.buttonStyle(.borderedProminent).disabled(!store.canCleanCollector)
                }
            }.padding(.horizontal, 24).padding(.vertical, 20)
        }
        .background(Color.primary.opacity(0.02))
        .dropDestination(for: String.self) { values, _ in
            guard !store.isCleaning, !store.isScanning else { return false }
            let items = values.compactMap { URL(string: $0) }.compactMap { store.snapshot?.items[$0] }.filter(canCollect)
            items.forEach(store.collect)
            return !items.isEmpty
        }
        .accessibilityIdentifier("storage.collector")
        .disabled(store.isCleaning)
    }
}

nonisolated struct StorageLocation: Identifiable {
    let url: URL
    let title: String
    let subtitle: String
    let symbol: String
    var id: URL { url }

    static func available() -> [StorageLocation] {
        var locations = [StorageLocation(url: URL(fileURLWithPath: "/", isDirectory: true), title: "Macintosh HD", subtitle: "内置磁盘", symbol: "internaldrive")]
        let home = StoragePath.userHomeDirectory
        locations.append(StorageLocation(url: home, title: "个人文件", subtitle: home.path, symbol: "house"))
        for (folder, title) in [("Downloads", "下载"), ("Desktop", "桌面"), ("Documents", "文稿")] {
            locations.append(StorageLocation(url: home.appendingPathComponent(folder, isDirectory: true), title: title, subtitle: "分析文件夹", symbol: "folder"))
        }
        for url in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey], options: [.skipHiddenVolumes]) ?? [] where url.path.hasPrefix("/Volumes/") {
            let title = (try? url.resourceValues(forKeys: [.volumeNameKey]))?.volumeName ?? url.lastPathComponent
            locations.append(StorageLocation(url: url, title: title, subtitle: "外置磁盘", symbol: "externaldrive"))
        }
        return locations
    }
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
