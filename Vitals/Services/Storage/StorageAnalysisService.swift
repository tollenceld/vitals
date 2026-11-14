import Foundation

nonisolated enum StorageAnalysisService {
    // Keep one user-requested scan bounded in both metadata memory and duration.
    static func scan(root: URL, entryLimit: Int = 2_000_000, timeLimit: TimeInterval = 180,
                     progress: (@Sendable (StorageScanProgress) -> Void)? = nil) throws -> StorageScanSnapshot {
        try Task.checkCancellation()
        let root = root.standardizedFileURL
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        let manager = FileManager.default
        let nestedMounts = Set((manager.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) ?? [])
            .filter { StoragePath.isDescendant($0, of: root) }.map { $0.standardizedFileURL.path })
        let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeTotalCapacityKey,
                                                        .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let volumeCapacity = rootValues.volumeTotalCapacity.map {
            StorageCapacity(total: Double($0), free: Double(rootValues.volumeAvailableCapacity ?? 0),
                            importantAvailable: rootValues.volumeAvailableCapacityForImportantUsage.map(Double.init))
        }
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else { throw StorageAnalysisError.invalidFolder }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .fileSizeKey]
        var skippedCount = 0
        var unreadablePaths: [URL] = []
        var incompleteDirectories = Set<URL>()
        var items: [URL: StorageItem] = [:]
        var signatures: [URL: StorageTreeSignature] = [:]
        var pending = [root]
        var pendingIndex = 0
        var inspectedCount = 0
        var directFileTotals: [URL: Int64] = [:]
        var directFileCounts: [URL: Int] = [:]
        var visibleFiles: [URL: [StorageItem]] = [:]
        var largestFiles: [StorageItem] = []
        var retainedFileCount = 0
        var reachedLimit = false
        let deadline = ContinuousClock.now.advanced(by: .seconds(max(0, timeLimit)))
        var lastProgress = Date.distantPast
        var lastPreview = Date()
        func markIncomplete(_ url: URL) {
            var parent = url
            while parent == root || StoragePath.isDescendant(parent, of: root) {
                incompleteDirectories.insert(parent)
                if parent == root { break }
                parent.deleteLastPathComponent()
            }
        }
        func snapshot(partial: Bool) throws -> StorageScanSnapshot {
            var aggregated = items
            for files in visibleFiles.values { for file in files { aggregated[file.url] = file } }
            for file in largestFiles { aggregated[file.url] = file }
            // Collapse small files into a non-deletable segment; retain directory totals
            // and the largest files even after their siblings have been compacted.
            let displayedByDirectory = Dictionary(grouping: aggregated.values.filter { !$0.isDirectory }, by: { $0.url.deletingLastPathComponent() })
            for (directory, size) in directFileTotals {
                let displayed = displayedByDirectory[directory] ?? []
                let omitted = (directFileCounts[directory] ?? 0) - displayed.count
                if omitted > 0 {
                    let url = directory.appendingPathComponent(".vitals-unlisted-" + UUID().uuidString)
                    aggregated[url] = StorageItem(url: url, isDirectory: false, isPackage: false, isSymbolicLink: false,
                                                 identity: StorageFileIdentity(device: 0, inode: 0, modifiedAt: .distantPast),
                                                 size: max(0, size - displayed.reduce(0) { $0 + $1.size }), omittedFileCount: omitted)
                }
            }
            var treeSignatures = signatures
            for (index, url) in aggregated.keys.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }).enumerated() {
                if index.isMultiple(of: 512) { try Task.checkCancellation() }
                guard var item = aggregated[url] else { continue }
                item.isIncomplete = item.isDirectory && (partial || incompleteDirectories.contains(url))
                if item.isDirectory { item.directorySignature = treeSignatures[url] ?? .init() }
                aggregated[url] = item
                let parent = url.deletingLastPathComponent()
                aggregated[parent]?.size += item.size
                if item.isDirectory, let signature = item.directorySignature {
                    treeSignatures[parent, default: .init()].merge(signature)
                }
            }
            let total = aggregated.values.filter { $0.url.deletingLastPathComponent() == root }.reduce(Int64(0)) { $0 + $1.size }
            return StorageScanSnapshot(root: root, items: aggregated, totalSize: total, skippedCount: skippedCount,
                                       reachedLimit: partial, scannedAt: Date(), unreadablePaths: unreadablePaths, inspectedCount: inspectedCount, volumeCapacity: volumeCapacity, rootSignature: treeSignatures[root] ?? .init())
        }
        func reportProgress(_ directory: URL) throws {
            if Date().timeIntervalSince(lastProgress) >= 0.5 {
                progress?(StorageScanProgress(count: inspectedCount, path: directory.path, preview: nil))
                lastProgress = Date()
            }
            if progress != nil && Date().timeIntervalSince(lastPreview) >= 8 {
                progress?(StorageScanProgress(count: inspectedCount, path: directory.path, preview: try snapshot(partial: true)))
                lastPreview = Date()
            }
        }
        while pendingIndex < pending.count {
            let directory = pending[pendingIndex]
            pendingIndex += 1
            if pendingIndex >= 1024 {
                pending.removeFirst(pendingIndex)
                pendingIndex = 0
            }
            try Task.checkCancellation()
            if inspectedCount >= entryLimit || items.count >= 100_000 || ContinuousClock.now >= deadline { reachedLimit = true; break }
            do {
                // Enumerate one level lazily: a directory containing millions of
                // entries must not allocate an unbounded array before limits apply.
                // A shallow enumerator can yield no entries for an unreadable
                // starting directory without invoking its child-error callback.
                guard manager.isReadableFile(atPath: directory.path) else { throw StorageAnalysisError.unreadableFolder }
                let directoryValues = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard directoryValues.isDirectory == true, directoryValues.isSymbolicLink != true,
                      StoragePath.isPhysicallyContained(directory, in: root) else {
                    throw StorageAnalysisError.changedItem
                }
                guard let children = manager.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
                                                        options: [.skipsSubdirectoryDescendants], errorHandler: { url, _ in
                    skippedCount += 1
                    markIncomplete(directory)
                    if unreadablePaths.count < 100 { unreadablePaths.append(url) }
                    return true
                }) else { throw StorageAnalysisError.unreadableFolder }
                var directories: [URL] = []
                var ancestor = directory
                var insidePackage = false
                while ancestor != root && StoragePath.isDescendant(ancestor, of: root) {
                    if items[ancestor]?.isPackage == true { insidePackage = true; break }
                    ancestor.deleteLastPathComponent()
                }
                for case let url as URL in children {
                    try Task.checkCancellation()
                    if nestedMounts.contains(url.standardizedFileURL.path) { continue }
                    if root.path == "/" && ["/System/Volumes", "/Volumes", "/dev", "/.vol", "/.nofollow", "/.resolve"].contains(url.path) { continue }
                    if inspectedCount >= entryLimit || items.count >= 100_000 || ContinuousClock.now >= deadline { reachedLimit = true; break }
                    do {
                        let values = try url.resourceValues(forKeys: keys)
                        let isLink = values.isSymbolicLink == true
                        let isDirectory = values.isDirectory == true
                        inspectedCount += 1
                        let size = isDirectory || isLink ? 0 : Int64(values.fileSize ?? 0)
                        let fileIdentity = try identity(at: url)
                        signatures[directory, default: .init()].include(url: url, identity: fileIdentity, size: size,
                            isDirectory: isDirectory, isPackage: values.isPackage == true, isLink: isLink)
                        if isDirectory || isLink {
                            items[url] = StorageItem(url: url, isDirectory: isDirectory, isPackage: values.isPackage == true,
                                                     isSymbolicLink: isLink, identity: fileIdentity, size: size)
                            if isDirectory && !isLink { directories.append(url) }
                        } else {
                            directFileTotals[directory, default: 0] += size
                            directFileCounts[directory, default: 0] += 1
                            let visible = visibleFiles[directory] ?? []
                            let keepVisible = (visible.count < 256 && retainedFileCount < 75_000) || (!visible.isEmpty && size > (visible.last?.size ?? 0))
                            let keepLargest = !insidePackage && (largestFiles.count < 300 || size > (largestFiles.last?.size ?? 0))
                            if keepVisible || keepLargest {
                                let file = StorageItem(url: url, isDirectory: false, isPackage: false, isSymbolicLink: false,
                                                       identity: fileIdentity, size: size)
                                if keepVisible {
                                    let updated = Array(StorageScanSnapshot.sorted(visible + [file]).prefix(256))
                                    retainedFileCount += updated.count - visible.count
                                    visibleFiles[directory] = updated
                                }
                                if keepLargest { largestFiles = Array(StorageScanSnapshot.sorted(largestFiles + [file]).prefix(300)) }
                            }
                        }
                    } catch {
                        skippedCount += 1
                        markIncomplete(directory)
                        if unreadablePaths.count < 100 { unreadablePaths.append(url) }
                    }
                    try reportProgress(directory)
                }
                // Breadth-first traversal covers Downloads, Movies, Library and apps
                // before spending the whole disk scan inside one deep dependency tree.
                directories.sort { scanPriority($0) < scanPriority($1) }
                pending.append(contentsOf: directories)
            } catch {
                if error is CancellationError { throw error }
                skippedCount += 1
                markIncomplete(directory)
                if unreadablePaths.count < 100 { unreadablePaths.append(directory) }
            }
            try reportProgress(directory)
            if reachedLimit { break }
        }
        try Task.checkCancellation()
        return try snapshot(partial: reachedLimit)
    }

    private static func scanPriority(_ url: URL) -> String {
        let priorities = ["Users": "0", "Downloads": "0", "Desktop": "1", "Documents": "2", "Movies": "3", "Pictures": "4", "Applications": "6", "Library": "8", "System": "9"]
        return (priorities[url.lastPathComponent] ?? "5") + url.path
    }

    static func identity(at url: URL) throws -> StorageFileIdentity {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber,
              let modified = attributes[.modificationDate] as? Date else { throw StorageAnalysisError.changedItem }
        return StorageFileIdentity(device: device.uint64Value, inode: inode.uint64Value, modifiedAt: modified)
    }

    static func validateForTrash(_ item: StorageItem, root: URL) throws {
        guard StoragePath.canTrash(item, root: root), !(item.isDirectory && item.isIncomplete) else { throw StorageAnalysisError.protectedItem }
        // Re-check physical containment and identity: an old scan must not delete
        // a replacement file or traverse a directory replaced by a symbolic link.
        let physicalRoot = root.resolvingSymlinksInPath()
        let physicalItem = item.url.resolvingSymlinksInPath()
        let relativeParts = item.url.standardizedFileURL.pathComponents.dropFirst(root.standardizedFileURL.pathComponents.count)
        let expectedItem = relativeParts.reduce(physicalRoot) { $0.appendingPathComponent($1) }
        guard StoragePath.isDescendant(physicalItem, of: physicalRoot),
              physicalItem == expectedItem,
              try identity(at: item.url) == item.identity else { throw StorageAnalysisError.changedItem }
        let values = try item.url.resourceValues(forKeys: [.isSymbolicLinkKey])
        let rootValues = try root.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values.isSymbolicLink != true, rootValues.isSymbolicLink != true else { throw StorageAnalysisError.changedItem }
        if item.isDirectory {
            guard let expected = item.directorySignature else { throw StorageAnalysisError.changedItem }
            let fresh = try scan(root: item.url, entryLimit: 500_000, timeLimit: 30)
            guard !fresh.isIncomplete else { throw StorageAnalysisError.validationIncomplete }
            guard fresh.rootSignature == expected, fresh.totalSize == item.size,
                  try identity(at: item.url) == item.identity else { throw StorageAnalysisError.changedItem }
        }
    }

    static func trash(_ items: [StorageItem], root: URL) -> StorageTrashResult {
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        var moved: [URL] = []
        var trashedURLs: [URL] = []
        var failures: [String] = []
        for item in StorageScanSnapshot.compactSelection(items) {
            do {
                // Coordinate with cooperating document providers. Revalidate inside
                // the coordinated operation; never fall back to permanent deletion.
                var coordinationError: NSError?
                var operationError: Error?
                let coordinator = NSFileCoordinator(filePresenter: nil)
                coordinator.coordinate(writingItemAt: item.url, options: .forDeleting, error: &coordinationError) { url in
                    do {
                        guard url.standardizedFileURL == item.url.standardizedFileURL else { throw StorageAnalysisError.changedItem }
                        try validateForTrash(item, root: root)
                        var resultingURL: NSURL?
                        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
                        moved.append(item.url)
                        if let resultingURL { trashedURLs.append(resultingURL as URL) }
                    } catch { operationError = error }
                }
                if let coordinationError { throw coordinationError }
                if let operationError { throw operationError }
            } catch {
                failures.append("\(item.name)：\(error.localizedDescription)")
            }
        }
        return StorageTrashResult(moved: moved, trashedURLs: trashedURLs, failures: failures)
    }
}

nonisolated struct StorageTrashResult: Sendable {
    let moved: [URL]
    let trashedURLs: [URL]
    let failures: [String]
}

nonisolated enum StorageAnalysisError: LocalizedError {
    case invalidFolder, unreadableFolder, changedItem, protectedItem, validationIncomplete

    var errorDescription: String? {
        switch self {
        case .invalidFolder: "请选择一个实际文件夹。"
        case .unreadableFolder: "无法读取这个文件夹，请重新选择并授权访问。"
        case .changedItem: "项目已发生变化，请重新扫描后再选择。"
        case .validationIncomplete: "未能完整校验这个目录，请缩小范围后重新扫描。"
        case .protectedItem: "此项目是受保护的目录或链接，不能在这里清理。"
        }
    }
}

nonisolated struct StorageScanProgress: Sendable {
    let count: Int
    let path: String
    let preview: StorageScanSnapshot?
}
