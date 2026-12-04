import XCTest
import ApplicationServices
@testable import Mullion

@MainActor
final class ActionDispatcherCycleTests: XCTestCase {

    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mullion-test-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func makeDispatcher() -> ActionDispatcher {
        ActionDispatcher(
            layoutStore: LayoutStore(url: tempDir.appendingPathComponent("layouts.json"), defaults: []),
            bindingsProvider: { [] }
        )
    }

    /// Distinct pids give distinct (non-CFEqual) elements. Both windows report
    /// the same pid and, having no real UI behind them, the same (nil) title:
    /// two same-titled windows of one app.
    private func window(_ fakePid: pid_t) -> AXWindow {
        AXWindow(element: AXUIElementCreateApplication(fakePid), pid: getpid())
    }

    /// Regression: the cycle was keyed on "pid:title", so a second window of
    /// the same app with the same title continued the first window's cycle
    /// instead of starting at the first zone.
    func test_sameTitledWindowsOfOneApp_cycleIndependently() {
        let dispatcher = makeDispatcher()
        let binding = UUID()
        let a = window(900_101)
        let b = window(900_102)

        XCTAssertEqual(dispatcher.advanceSnapCycle(for: a, bindingID: binding, count: 3), 0)
        XCTAssertEqual(dispatcher.advanceSnapCycle(for: b, bindingID: binding, count: 3), 0,
                       "window B's first press starts its own cycle")
        XCTAssertEqual(dispatcher.advanceSnapCycle(for: a, bindingID: binding, count: 3), 1)
        XCTAssertEqual(dispatcher.advanceSnapCycle(for: b, bindingID: binding, count: 3), 1)
    }

    func test_sameWindow_cyclesAndWraps_perBinding() {
        let dispatcher = makeDispatcher()
        let left = UUID()
        let right = UUID()
        let a = window(900_103)

        let presses = (0..<4).map { _ in dispatcher.advanceSnapCycle(for: a, bindingID: left, count: 3) }
        XCTAssertEqual(presses, [0, 1, 2, 0])
        XCTAssertEqual(dispatcher.advanceSnapCycle(for: a, bindingID: right, count: 2), 0,
                       "another binding keeps its own position")
    }

    func test_cycleTable_staysBounded() {
        let dispatcher = makeDispatcher()
        let binding = UUID()
        for offset in 0..<(ActionDispatcher.snapCycleCapacity * 2) {
            _ = dispatcher.advanceSnapCycle(for: window(901_000 + pid_t(offset)), bindingID: binding, count: 2)
        }
        XCTAssertLessThanOrEqual(dispatcher.snapCycleStateCount, ActionDispatcher.snapCycleCapacity)
    }
}
