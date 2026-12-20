import XCTest
import UIKit
import ImageIO
@testable import WallpaperSetter

extension TweakServicesTests {
    func testCacheCleanerAllowlistSizeDeleteAndLargeFiles() throws {
        XCTAssertTrue(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/Library/Caches"))
        XCTAssertTrue(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/tmp"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/Documents"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/Library/Caches/../Documents"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("/private/var/mobile/Containers/Data/Application/ABC/tmp/./x"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("Library/Caches"))
        XCTAssertFalse(CacheCleanerService.isAllowedCleanTarget("/tmp/./x"))

        let container = tempRoot.appendingPathComponent("Containers/App1", isDirectory: true)
        let caches = container.appendingPathComponent("Library/Caches", isDirectory: true)
        let tmp = container.appendingPathComponent("tmp", isDirectory: true)
        let documents = container.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        let cacheFile = caches.appendingPathComponent("blob.bin")
        try Data(repeating: 0x11, count: 4096).write(to: cacheFile)
        try FileManager.default.createDirectory(at: caches.appendingPathComponent("nested"), withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 2048).write(to: caches.appendingPathComponent("nested/small.bin"))
        try Data(repeating: 0x33, count: 1024).write(to: tmp.appendingPathComponent("temp.bin"))
        let documentFile = documents.appendingPathComponent("save.dat")
        try Data(repeating: 0x44, count: 10_000).write(to: documentFile)
        try Data(repeating: 0x55, count: 500).write(to: documents.appendingPathComponent("small.dat"))

        XCTAssertEqual(CacheCleanerService.directorySize(atPath: caches.path), 6144)
        XCTAssertEqual(CacheCleanerService.directorySize(atPath: tempRoot.appendingPathComponent("missing").path), 0)

        let service = CacheCleanerService(usesGrants: false)
        let scanned = service.scanLocalContainers([(uuid: "App1", bundleID: "com.example.app", path: container.path)])
        XCTAssertEqual(scanned.count, 1)
        XCTAssertEqual(scanned.first?.cachesBytes, 6144)
        XCTAssertEqual(scanned.first?.tmpBytes, 1024)
        XCTAssertEqual(scanned.first?.hasCaches, true)
        XCTAssertEqual(scanned.first?.hasTmp, true)

        let cachesTarget = CacheRegion.caches.path(in: container.path)
        let report = try service.deleteContents(atPath: cachesTarget)
        XCTAssertEqual(report.freedBytes, 6144)
        XCTAssertEqual(report.removedItems, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: caches.path))
        XCTAssertEqual((try FileManager.default.contentsOfDirectory(atPath: caches.path)).count, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("temp.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentFile.path))

        XCTAssertThrowsError(try service.deleteContents(atPath: documents.path)) { error in
            guard case CacheCleanerError.invalidTarget = error else { return XCTFail("Unexpected \(error)") }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentFile.path))
        XCTAssertThrowsError(try service.deleteContents(atPath: "/private/var/mobile/Library/Caches"))
        XCTAssertThrowsError(try service.deleteContents(atPath: "/private/var/mobile/Containers/Data/Application/ABC/Library/Caches"))
        XCTAssertThrowsError(try service.deleteContents(atPath: container.appendingPathComponent("missing-caches").path))

        let second = try service.clean(container: scanned[0], region: .tmp)
        XCTAssertEqual(second.freedBytes, 1024)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("temp.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentFile.path))

        let bad = CacheContainer(id: "bad", bundleID: "bad", path: container.path + "/../App1", cachesBytes: 0, tmpBytes: 0,
                                 accessible: true, hasCaches: true, hasTmp: false)
        XCTAssertThrowsError(try service.clean(container: bad, region: .caches))

        try Data(repeating: 0x66, count: 4096).write(to: caches.appendingPathComponent("big.bin"))
        let containers = [CacheContainer(id: "App1", bundleID: "App1", path: container.path, cachesBytes: 4096, tmpBytes: 0,
                                         accessible: true, hasCaches: true, hasTmp: true)]
        let large = service.findLargeFiles(containers: containers, threshold: 4000, limit: 10)
        XCTAssertEqual(large.count, 2)
        XCTAssertEqual(large.first?.bytes, 10_000)
        XCTAssertTrue(large.contains { $0.region == "Documents" && $0.path.hasSuffix("save.dat") })
        XCTAssertTrue(large.contains { $0.region == "Caches" && $0.path.hasSuffix("big.bin") })
        XCTAssertFalse(large.contains { $0.path.hasSuffix("small.dat") })
        XCTAssertTrue(FileManager.default.fileExists(atPath: documentFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: caches.appendingPathComponent("big.bin").path))
    }

}
