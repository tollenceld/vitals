import Foundation
import Darwin
import CryptoKit

nonisolated struct StorageItem: Identifiable, Hashable, Sendable {
    let url: URL
    let isDirectory: Bool
    let isPackage: Bool
    let isSymbolicLink: Bool
    let identity: StorageFileIdentity
    var size: Int64
    var isIncomplete = false
    var omittedFileCount = 0
    var directorySignature: StorageTreeSignature? = nil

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
    let rootSignature: StorageTreeSignature

    private let childrenByDirectory: [URL: [StorageItem]]
    private let largeFiles: [StorageItem]

    init(root: URL, items: [URL: StorageItem], totalSize: Int64, skippedCount: Int, reachedLimit: Bool, scannedAt: Date, unreadablePaths: [URL] = [], inspectedCount: Int? = nil, volumeCapacity: StorageCapacity? = nil, rootSignature: StorageTreeSignature = .init()) {
        self.root = root
        self.items = items
        self.totalSize = totalSize
        self.skippedCount = skippedCount
        self.reachedLimit = reachedLimit
        self.volumeCapacity = volumeCapacity
        self.rootSignature = rootSignature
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

    static func isPhysicallyContained(_ url: URL, in root: URL) -> Bool {
        let physicalRoot = root.resolvingSymlinksInPath()
        let relative = url.standardizedFileURL.pathComponents.dropFirst(root.standardizedFileURL.pathComponents.count)
        let expected = relative.reduce(physicalRoot) { $0.appendingPathComponent($1) }
        return (url == root || isDescendant(url, of: root)) && url.resolvingSymlinksInPath() == expected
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

// Order-independent digest of metadata, not file contents. A directory's signature
// includes every inspected descendant, including entries omitted from the UI index.
nonisolated struct StorageTreeSignature: Hashable, Sendable {
    private var digest = [UInt8](repeating: 0, count: 32)
    private(set) var entryCount = 0

    mutating func include(url: URL, identity: StorageFileIdentity, size: Int64,
                          isDirectory: Bool, isPackage: Bool, isLink: Bool) {
        var data = Data(url.standardizedFileURL.path.utf8)
        data.append(0)
        for value in [identity.device, identity.inode, identity.modifiedAt.timeIntervalSince1970.bitPattern,
                      UInt64(bitPattern: size), isDirectory ? 1 : 0, isPackage ? 1 : 0, isLink ? 1 : 0] {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        for (index, byte) in SHA256.hash(data: data).enumerated() { digest[index] ^= byte }
        entryCount += 1
    }

    mutating func merge(_ other: StorageTreeSignature) {
        for index in digest.indices { digest[index] ^= other.digest[index] }
        entryCount += other.entryCount
    }
}
