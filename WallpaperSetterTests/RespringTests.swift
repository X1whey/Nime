import XCTest
@testable import WallpaperSetter

final class RespringTests: XCTestCase {
    func testMethodSelectionUsesFirstSuccessfulAttemptInOrder() {
        let attempts = [
            RespringAttempt(method: .neoSpring, ok: false, detail: "errno=1"),
            RespringAttempt(method: .fbsSystemService, ok: true, detail: "fbs exit=0"),
            RespringAttempt(method: .notify, ok: true, detail: "notify_post=0")
        ]
        let report = RespringReport.select(from: attempts)
        XCTAssertTrue(report.ok)
        XCTAssertEqual(report.method, .fbsSystemService)
        XCTAssertEqual(report.detail, "fbs exit=0")
        XCTAssertEqual(report.attempts, attempts)
    }

    func testMethodSelectionReportsNoneWhenAllMethodsFail() {
        let attempts = [
            RespringAttempt(method: .neoSpring, ok: false, detail: "neoSpring timeout"),
            RespringAttempt(method: .fbsSystemService, ok: false, detail: "fbs unavailable"),
            RespringAttempt(method: .notify, ok: false, detail: "notify_post unavailable")
        ]
        let report = RespringReport.select(from: attempts)
        XCTAssertFalse(report.ok)
        XCTAssertNil(report.method)
        XCTAssertTrue(report.userMessage.contains(L("не найден", "No working home screen restart method")), report.userMessage)
        XCTAssertTrue(report.userMessage.contains("NeoSpring (WebKit)"), report.userMessage)
        XCTAssertTrue(report.userMessage.contains("FBSSystemService / SBSRelaunchAction"), report.userMessage)
    }

    func testNotifyAttemptReportsFailureOnIOS27() {
        let report = RespringReport.select(from: [
            RespringAttempt(method: .notify, ok: false, detail: "notify_post=0 (on iOS 27 notifications do not restart SpringBoard)")
        ])
        XCTAssertFalse(report.ok)
        XCTAssertNil(report.method)
        XCTAssertTrue(report.userMessage.contains(L("не найден", "No working home screen restart method")), report.userMessage)
    }

    func testRespringDoesNotRunWithoutConfirmation() {
        var calls = 0
        let model = RespringModel(performer: {
            calls += 1
            return RespringReport.select(from: [
                RespringAttempt(method: .neoSpring, ok: true, detail: "neoSpring=0")
            ])
        })

        model.confirm()
        XCTAssertEqual(calls, 0)
        XCTAssertFalse(model.busy)
        XCTAssertNil(model.message)

        model.requestConfirmation()
        XCTAssertTrue(model.showConfirmation)
        model.cancel()
        XCTAssertFalse(model.showConfirmation)
        model.confirm()
        XCTAssertEqual(calls, 0)
    }

    func testConfirmRunsRespringAfterConfirmation() {
        var calls = 0
        let model = RespringModel(performer: {
            calls += 1
            return RespringReport.select(from: [
                RespringAttempt(method: .neoSpring, ok: true, detail: "neoSpring=0")
            ])
        })
        let done = expectation(description: "respring finished")
        model.requestConfirmation()
        XCTAssertTrue(model.showConfirmation)
        model.confirm()
        XCTAssertFalse(model.showConfirmation)

        for _ in 0..<40 where model.message == nil {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        done.fulfill()
        wait(for: [done], timeout: 1)
        XCTAssertEqual(calls, 1)
        XCTAssertFalse(model.busy)
        XCTAssertFalse(model.messageIsError)
        XCTAssertTrue(model.message?.contains(L("NeoSpring запущен через WebKit", "NeoSpring started through WebKit")) == true, model.message ?? "nil")
    }

    func testHotd0gPerformUsesRunnerResult() {
        let original = RespringService.hotd0gRunner
        defer { RespringService.hotd0gRunner = original }
        RespringService.hotd0gRunner = { (true, "kill", "kill(123, SIGKILL)=0") }
        let report = RespringService.perform(.hotd0g)
        XCTAssertTrue(report.ok)
        XCTAssertEqual(report.method, .hotd0g)
        XCTAssertTrue(report.detail.contains("kill"))
        XCTAssertTrue(report.userMessage.contains(L("Перезапуск рабочего стола запущен через Hotd0g", "Home screen restart started through Hotd0g")))
    }

    func testHotd0gPerformReportsFailureWhenRunnerFails() {
        let original = RespringService.hotd0gRunner
        defer { RespringService.hotd0gRunner = original }
        RespringService.hotd0gRunner = { (false, "none", "kill failed") }
        let report = RespringService.perform(.hotd0g)
        XCTAssertFalse(report.ok)
        XCTAssertNil(report.method)
    }

    func testDefaultPerformUsesNeoSpring() {
        let original = RespringService.neoSpringRunner
        defer { RespringService.neoSpringRunner = original }
        RespringService.neoSpringRunner = { (true, "ok") }
        let report = RespringService.perform()
        XCTAssertEqual(report.method, .neoSpring)
    }

    func testNeoSpringPerformUsesRunnerResult() {
        let original = RespringService.neoSpringRunner
        defer { RespringService.neoSpringRunner = original }
        RespringService.neoSpringRunner = { (true, "started") }
        let report = RespringService.perform(.neoSpring)
        XCTAssertTrue(report.ok)
        XCTAssertEqual(report.method, .neoSpring)
        XCTAssertTrue(report.detail.contains("started"))
        XCTAssertTrue(report.userMessage.contains(L("NeoSpring запущен через WebKit", "NeoSpring started through WebKit")))
    }

    func testNeoSpringPerformReportsFailureWhenRunnerFails() {
        let original = RespringService.neoSpringRunner
        defer { RespringService.neoSpringRunner = original }
        RespringService.neoSpringRunner = { (false, "timeout") }
        let report = RespringService.perform(.neoSpring)
        XCTAssertFalse(report.ok)
        XCTAssertNil(report.method)
    }
}
