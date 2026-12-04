import AppKit
import XCTest
@testable import Mullion

/// Regression cover for hosted test runs launching the whole app (menu bar
/// item, mouse tap, hotkeys, seeding the real config, workspace auto-restore
/// moving the user's windows) instead of a bare NSApplication.
@MainActor
final class LaunchEnvironmentTests: XCTestCase {

    func test_testHost_runsWithoutTheAppDelegate() {
        XCTAssertTrue(LaunchEnvironment.isHostingUnitTests(),
                      "this run's environment must be recognised as a test host")
        XCTAssertFalse(NSApplication.shared.delegate is AppDelegate,
                       "the test host must not bring up the app")
        XCTAssertFalse(LaunchEnvironment.isHostingUnitTests(environment: [:]),
                       "a normal launch must still start the app")
    }
}
