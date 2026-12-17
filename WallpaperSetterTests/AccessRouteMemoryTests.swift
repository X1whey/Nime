import XCTest
@testable import WallpaperSetter

final class AccessRouteMemoryTests: XCTestCase {

    private func freshDefaults() -> UserDefaults {
        let name = "AccessRouteMemoryTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // MARK: - prioritize (чистая функция порядка)

    func testPrioritizeWithoutPreferenceKeepsOrder() {
        let routes = ["bookmark", "inode", "library"]
        XCTAssertEqual(AccessRouteMemory.prioritize(routes, preferred: nil), routes)
    }

    func testPrioritizeMovesPreferredRouteFirst() {
        let routes = ["bookmark", "inode", "library"]
        XCTAssertEqual(AccessRouteMemory.prioritize(routes, preferred: "library"), ["library", "bookmark", "inode"])
    }

    func testPrioritizeIgnoresUnknownPreference() {
        let routes = ["bookmark", "inode", "library"]
        XCTAssertEqual(AccessRouteMemory.prioritize(routes, preferred: "photos-traversal"), routes)
    }

    func testPrioritizeIgnoresEmptyPreference() {
        let routes = ["bookmark", "inode", "library"]
        XCTAssertEqual(AccessRouteMemory.prioritize(routes, preferred: ""), routes)
    }

    func testPrioritizeCreatesNoDuplicates() {
        let routes = ["a", "b", "c"]
        let ordered = AccessRouteMemory.prioritize(routes, preferred: "b")
        XCTAssertEqual(ordered.count, 3)
        XCTAssertEqual(Set(ordered), Set(routes))
    }

    func testPrioritizeOnEmptyListStaysEmpty() {
        XCTAssertEqual(AccessRouteMemory.prioritize([], preferred: "bookmark"), [])
    }

    // MARK: - память маршрута (UserDefaults)

    func testPreferredRouteStartsNilAndRecordsSuccess() {
        let defaults = freshDefaults()
        let memory = AccessRouteMemory(domain: "wallpaper", defaults: defaults)
        XCTAssertNil(memory.preferredRoute)
        memory.recordSuccess("inode")
        XCTAssertEqual(memory.preferredRoute, "inode")
    }

    func testRecordSuccessOverwritesPreviousRoute() {
        let defaults = freshDefaults()
        let memory = AccessRouteMemory(domain: "wallpaper", defaults: defaults)
        memory.recordSuccess("bookmark")
        memory.recordSuccess("library")
        XCTAssertEqual(memory.preferredRoute, "library")
    }

    func testRecordSuccessIgnoresEmptyName() {
        let defaults = freshDefaults()
        let memory = AccessRouteMemory(domain: "wallpaper", defaults: defaults)
        memory.recordSuccess("")
        XCTAssertNil(memory.preferredRoute)
    }

    func testRecordFailureClearsSavedRoute() {
        let defaults = freshDefaults()
        let memory = AccessRouteMemory(domain: "wallpaper", defaults: defaults)
        memory.recordSuccess("inode")
        memory.recordFailure(of: "inode")
        XCTAssertNil(memory.preferredRoute)
    }

    func testRecordFailureKeepsOtherRoutes() {
        let defaults = freshDefaults()
        let memory = AccessRouteMemory(domain: "wallpaper", defaults: defaults)
        memory.recordSuccess("inode")
        memory.recordFailure(of: "bookmark")
        XCTAssertEqual(memory.preferredRoute, "inode")
    }

    func testDomainsAreIndependent() {
        let defaults = freshDefaults()
        let wallpaper = AccessRouteMemory(domain: "wallpaper", defaults: defaults)
        let passcode = AccessRouteMemory(domain: "passcode", defaults: defaults)
        wallpaper.recordSuccess("bookmark")
        XCTAssertNil(passcode.preferredRoute)
        passcode.recordSuccess("fid-caches")
        XCTAssertEqual(wallpaper.preferredRoute, "bookmark")
        XCTAssertEqual(passcode.preferredRoute, "fid-caches")
    }

    func testFailureThenRediscoveryKeepsWorking() {
        let defaults = freshDefaults()
        let memory = AccessRouteMemory(domain: "passcode", defaults: defaults)
        memory.recordSuccess("fid-caches")
        memory.recordFailure(of: "fid-caches")
        XCTAssertNil(memory.preferredRoute)
        memory.recordSuccess("photos-5dot")
        XCTAssertEqual(memory.preferredRoute, "photos-5dot")
    }
}
