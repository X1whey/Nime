import XCTest
@testable import WallpaperSetter

final class RespringTests: XCTestCase {
    func testMethodSelectionUsesFirstSuccessfulAttemptInOrder() {
        let attempts = [
            RespringAttempt(method: .kill, ok: false, detail: "errno=1"),
            RespringAttempt(method: .launchctl, ok: true, detail: "launchctl exit=0"),
            RespringAttempt(method: .notify, ok: true, detail: "notify_post=0")
        ]
        let report = RespringReport.select(from: attempts)
        XCTAssertTrue(report.ok)
        XCTAssertEqual(report.method, .launchctl)
        XCTAssertEqual(report.detail, "launchctl exit=0")
        XCTAssertEqual(report.attempts, attempts)
    }

    func testMethodSelectionReportsNoneWhenAllMethodsFail() {
        let attempts = [
            RespringAttempt(method: .kill, ok: false, detail: "kill=-1 errno=1"),
            RespringAttempt(method: .launchctl, ok: false, detail: "launchctl exit=1"),
            RespringAttempt(method: .notify, ok: false, detail: "notify_post unavailable")
        ]
        let report = RespringReport.select(from: attempts)
        XCTAssertFalse(report.ok)
        XCTAssertNil(report.method)
        XCTAssertTrue(report.userMessage.contains("не найден"), report.userMessage)
        XCTAssertTrue(report.userMessage.contains("SIGKILL / killall"), report.userMessage)
        XCTAssertTrue(report.userMessage.contains("launchctl kickstart"), report.userMessage)
    }

    func testNotifyMessageDoesNotClaimConfirmedRestart() {
        let report = RespringReport.select(from: [
            RespringAttempt(method: .notify, ok: true, detail: "notify_post=0")
        ])
        XCTAssertTrue(report.ok)
        XCTAssertEqual(report.method, .notify)
        XCTAssertTrue(report.userMessage.contains("не подтверждает"), report.userMessage)
    }

    func testRespringDoesNotRunWithoutConfirmation() {
        var calls = 0
        let model = RespringModel(performer: {
            calls += 1
            return RespringReport.select(from: [
                RespringAttempt(method: .kill, ok: true, detail: "kill=0")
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
                RespringAttempt(method: .kill, ok: true, detail: "kill=0")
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
        XCTAssertTrue(model.message?.contains("SIGKILL / killall") == true, model.message ?? "nil")
    }
}
