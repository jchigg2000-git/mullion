import AppKit

// Top-level code in main.swift is nonisolated by default, but AppKit's main
// entry IS the main thread and AppDelegate is @MainActor. Assume isolation so
// the compiler accepts the calls; runtime correctness is guaranteed by AppKit
// invoking `main` on the main thread.
MainActor.assumeIsolated {
    // As a unit-test host, run a bare NSApplication: the tests need its run
    // loop, not the app (see `LaunchEnvironment.isHostingUnitTests`).
    let delegate: AppDelegate? = LaunchEnvironment.isHostingUnitTests() ? nil : AppDelegate()
    NSApplication.shared.delegate = delegate
    // `NSApplication.delegate` is weak; keep ours alive for the app's lifetime.
    withExtendedLifetime(delegate) {
        NSApplication.shared.run()
    }
}
