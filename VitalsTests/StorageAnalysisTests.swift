import Foundation
import Testing
@testable import Vitals

struct StorageAnalysisTests {
    @Test func capacityIncludesReclaimableSpaceWithoutDoubleCountingFreeBytes() {
        let capacity = StorageCapacity(total: 1000, free: 110, importantAvailable: 310)
        #expect(capacity.available == 310)
        #expect(capacity.reclaimable == 200)
        #expect(capacity.used == 690)
        #expect(capacity.percentage == 69)
    }

    @Test func capacityFallsBackAndClampsInvalidValues() {
        #expect(StorageCapacity(total: 1000, free: 110, importantAvailable: nil).available == 110)
        #expect(StorageCapacity(total: 1000, free: 110, importantAvailable: -1).available == 110)
        #expect(StorageCapacity(total: 1000, free: 110, importantAvailable: 100).available == 110)
        #expect(StorageCapacity(total: 1000, free: 110, importantAvailable: 1100).available == 1000)
        #expect(StorageCapacity(total: 0, free: 10, importantAvailable: 20).percentage == 0)
    }

    @Test func compactIndexPreservesAllFileSizesAndLargestFiles() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        for i in 1...400 { _ = try write("file-\(i)", size: i, in: root) }
        let snapshot = try StorageAnalysisService.scan(root: root)
        #expect(snapshot.totalSize == 80_200)
        #expect(snapshot.inspectedCount == 400)
        #expect(snapshot.largestFiles().first?.size == 400)
        #expect(snapshot.largestFiles().count == 300)
        #expect(snapshot.children(of: root).reduce(Int64(0)) { $0 + $1.size } == 80_200)
        let summary = try #require(snapshot.items.values.first { $0.omittedFileCount > 0 })
        #expect(!StoragePath.canTrash(summary, root: root))
        #expect(!snapshot.isIncomplete)
    }

    @Test func unreadableDirectoryDoesNotInvalidateCompleteSibling() throws {
        let root = try fixture()
        let denied = root.appendingPathComponent("denied", isDirectory: true)
        let good = root.appendingPathComponent("good", isDirectory: true)
        try FileManager.default.createDirectory(at: denied, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: good, withIntermediateDirectories: true)
        _ = try write("large.bin", size: 100, in: good)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: denied.path)
            try? FileManager.default.removeItem(at: root)
        }
        let scan = try StorageAnalysisService.scan(root: root)
        #expect(scan.isIncomplete)
        #expect(scan.unreadablePaths.contains(denied))
        #expect(scan.items[good]?.isIncomplete == false)
        #expect(scan.items[good]?.size == 100)
        #expect(scan.items[denied]?.isIncomplete == true)
    }

    @MainActor
    @Test func reviewedCleanupRefreshesTheListAndLeavesOtherFilesUntouched() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = try write("selected.bin", size: 10, in: root)
        let kept = try write("kept.bin", size: 20, in: root)
        let store = StorageAnalysisStore()
        store.scan(root: root)
        for _ in 0..<500 where store.isScanning { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!store.isScanning)
        let item = try #require(store.snapshot?.items[selected])
        store.collect(item)
        // A changed collection must not silently replace the reviewed set.
        store.cleanCollector(reviewedItems: [])
        #expect(!store.isCleaning)
        store.cleanCollector(reviewedItems: [item])
        for _ in 0..<500 where store.isCleaning || store.isScanning { try await Task.sleep(for: .milliseconds(10)) }
        let result = try #require(store.lastTrashResult)
        defer { for url in result.trashedURLs { try? FileManager.default.removeItem(at: url) } }
        #expect(result.moved == [selected])
        #expect(result.failures.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: selected.path))
        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(store.collector.isEmpty)
        #expect(store.snapshot?.totalSize == 20)
        #expect(store.notice?.contains("1 项") == true)
    }

    private func fixture() throws -> URL {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".vitals-storage-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func write(_ name: String, size: Int, in root: URL) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(repeating: 42, count: size).write(to: url)
        return url
    }

    @Test func scanSortsFilesAndAggregatesDirectoriesWithoutDoubleCounting() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let large = try write("large.bin", size: 900, in: nested)
        _ = try write("small.bin", size: 100, in: root)
        let scan = try StorageAnalysisService.scan(root: root)
        #expect(scan.totalSize == 1000)
        #expect(scan.children(of: root).map(\.name) == ["nested", "small.bin"])
        #expect(scan.items[nested]?.size == 900)
        #expect(scan.largestFiles().first?.url == large)
        #expect(!scan.isIncomplete)
    }

    @Test func directorySignatureIsStableAndComplete() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try write("payload.bin", size: 75, in: folder)
        let first = try StorageAnalysisService.scan(root: root)
        let second = try StorageAnalysisService.scan(root: root)
        #expect(first.rootSignature == second.rootSignature)
        #expect(first.rootSignature.entryCount == 2)
        let item = try #require(first.items[folder])
        #expect(item.directorySignature?.entryCount == 1)
        try StorageAnalysisService.validateForTrash(item, root: root)
    }

    @Test func cleanupRejectsNestedChangesEvenWhenSelectedDirectoryTimestampIsUnchanged() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("folder", isDirectory: true)
        let nested = folder.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        _ = try write("payload.bin", size: 10, in: nested)
        let scan = try StorageAnalysisService.scan(root: root)
        let item = try #require(scan.items[folder])
        _ = try write("payload.bin", size: 20, in: nested)
        // File content changes need not update any ancestor's modification date.
        #expect(try StorageAnalysisService.identity(at: folder) == item.identity)
        #expect(throws: StorageAnalysisError.self) { try StorageAnalysisService.validateForTrash(item, root: root) }
    }

    @Test func timeLimitProducesExplicitlyPartialResults() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try write("file.bin", size: 10, in: root)
        let scan = try StorageAnalysisService.scan(root: root, timeLimit: 0)
        #expect(scan.reachedLimit)
        #expect(scan.isIncomplete)
        #expect(scan.inspectedCount == 0)
    }

    @MainActor @Test func analysisStartsOnlyAfterAnExplicitRequest() {
        let store = StorageAnalysisStore()
        #expect(store.snapshot == nil)
        #expect(!store.isScanning)
        #expect(store.collector.isEmpty)
    }

    @Test func scanDoesNotFollowSymbolicLinksOutsideSelectedFolder() throws {
        let root = try fixture()
        let outside = try fixture()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: outside) }
        _ = try write("outside.bin", size: 1000, in: outside)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: outside)
        let scan = try StorageAnalysisService.scan(root: root)
        #expect(scan.items.count == 1)
        #expect(scan.totalSize == 0)
        #expect(scan.largestFiles().isEmpty)
    }

    @Test func scanMarksBoundedResultsAsIncomplete() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        for n in 0..<5 { _ = try write("\(n).bin", size: 10, in: root) }
        let scan = try StorageAnalysisService.scan(root: root, entryLimit: 2)
        #expect(scan.reachedLimit)
        #expect(scan.isIncomplete)
        #expect(scan.items.count == 2)
    }

    @Test func cleanupRejectsDirectoriesWithIncompleteMeasurements() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let item = StorageItem(url: dir, isDirectory: true, isPackage: false, isSymbolicLink: false,
                               identity: try StorageAnalysisService.identity(at: dir), size: 10, isIncomplete: true)
        #expect(throws: StorageAnalysisError.self) { try StorageAnalysisService.validateForTrash(item, root: root) }
    }

    @Test func cancelledScanDoesNotPublishACompleteResult() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try StorageAnalysisService.scan(root: root)
        }
        do {
            _ = try await task.value
            Issue.record("Cancelled scan should throw")
        } catch is CancellationError { }
    }

    @Test func packageContentsAreCountedButNotRepeatedInLargeFileList() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let package = root.appendingPathComponent("Example.app", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        _ = try write("payload.bin", size: 500, in: package)
        let scan = try StorageAnalysisService.scan(root: root)
        #expect(scan.totalSize == 500)
        #expect(scan.largestFiles().map(\.url) == [package])
    }

    @Test func cleanupCompactsParentAndDescendantSelections() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = try write("file.bin", size: 20, in: dir)
        let scan = try StorageAnalysisService.scan(root: root)
        let selected = StorageScanSnapshot.compactSelection([scan.items[dir]!, scan.items[file]!, scan.items[dir]!])
        #expect(selected.map(\.url) == [dir])
        #expect(selected.reduce(0) { $0 + $1.size } == 20)
    }

    @Test func cleanupRejectsAFileChangedSinceScan() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try write("changed.bin", size: 10, in: root)
        let scan = try StorageAnalysisService.scan(root: root)
        _ = try write("changed.bin", size: 20, in: root)
        #expect(throws: StorageAnalysisError.self) { try StorageAnalysisService.validateForTrash(scan.items[file]!, root: root) }
    }

    @Test func cleanupRejectsSymlinkReplacementOfAnAncestor() throws {
        let root = try fixture()
        let outside = try fixture()
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: outside) }
        let dir = root.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = try write("file.bin", size: 10, in: dir)
        let scan = try StorageAnalysisService.scan(root: root)
        let destination = outside.appendingPathComponent("moved", isDirectory: true)
        try FileManager.default.moveItem(at: dir, to: destination)
        try FileManager.default.createSymbolicLink(at: dir, withDestinationURL: destination)
        #expect(throws: StorageAnalysisError.self) { try StorageAnalysisService.validateForTrash(scan.items[file]!, root: root) }
    }

    @Test func cleanupMovesOnlySelectedFixtureToTrash() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = try write("vitals-trash-fixture-\(UUID().uuidString).bin", size: 10, in: root)
        let kept = try write("keep.bin", size: 20, in: root)
        let scan = try StorageAnalysisService.scan(root: root)
        let result = StorageAnalysisService.trash([scan.items[selected]!], root: root)
        defer { for url in result.trashedURLs { try? FileManager.default.removeItem(at: url) } }
        #expect(result.failures.isEmpty)
        #expect(result.moved == [selected])
        #expect(!FileManager.default.fileExists(atPath: selected.path))
        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(result.trashedURLs.count == 1)
    }

    @Test func cleanupProtectsTheSelectedRootAndStandardHomeFolders() throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let identity = try StorageAnalysisService.identity(at: root)
        let item = StorageItem(url: root, isDirectory: true, isPackage: false, isSymbolicLink: false, identity: identity, size: 0)
        #expect(!StoragePath.canTrash(item, root: root))
        let home = StoragePath.userHomeDirectory
        let downloads = StorageItem(url: home.appendingPathComponent("Downloads"), isDirectory: true, isPackage: false, isSymbolicLink: false, identity: identity, size: 100)
        #expect(!StoragePath.canTrash(downloads, root: home))
    }
}
