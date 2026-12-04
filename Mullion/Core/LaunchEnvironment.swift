import Foundation

/// How this process was launched.
enum LaunchEnvironment {
    /// True when this binary was started as the host for the unit-test
    /// bundle (`TEST_HOST` in `project.yml`), not as the app.
    ///
    /// Hosted tests run the app's `main`, so without this check a test run
    /// would bring up the whole app: a second menu bar item, a second mouse
    /// event tap and duplicate global hotkeys alongside an installed copy,
    /// default bindings seeded into the real `Application Support/Mullion`,
    /// and — since the test host shares the app's bundle ID and Developer ID
    /// signature, and so its Accessibility grant — a workspace auto-restore
    /// that moves the user's windows.
    ///
    /// Xcode has used different variables across versions to point the
    /// injected XCTest runtime at its bundle; any one of them is enough.
    static func isHostingUnitTests(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        if environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
            || environment["XCTestSessionIdentifier"] != nil {
            return true
        }
        return environment["DYLD_INSERT_LIBRARIES"]?.contains("libXCTestBundleInject") ?? false
    }
}
