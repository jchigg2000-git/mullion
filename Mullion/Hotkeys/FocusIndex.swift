import AppKit
import ApplicationServices
import os

/// Per-zone MRU list of windows recently placed into each zone. Populated
/// by every successful `.snap` and consulted by every `.focus` dispatch.
///
/// v1 populates the MRU only on snap. Observer-driven updates from
/// `kAXFocusedWindowChangedNotification` are intentionally deferred —
/// "snap a window, later focus it back" is the dominant `.focus` flow
/// and doesn't need them. Entries for terminated processes are cleared
/// via `NSWorkspace.didTerminateApplicationNotification`; entries for
/// windows closed while their app keeps running are dropped when a focus
/// lookup reaches them (`isWindowAlive`).
final class FocusIndex {
    private let log = Logger(subsystem: "com.mullion.Mullion", category: "focus-index")
    private var byZone: [UUID: [Entry]] = [:]
    private let perZoneCap: Int
    private var terminationObserver: NSObjectProtocol?

    /// Whether a recorded window can still be raised. Injectable so tests
    /// don't need real windows.
    private let isWindowAlive: (AXUIElement, pid_t) -> Bool

    private struct Entry {
        let element: AXUIElement
        let pid: pid_t
    }

    init(perZoneCap: Int = 32,
         isWindowAlive: @escaping (AXUIElement, pid_t) -> Bool = FocusIndex.windowIsAlive) {
        self.perZoneCap = perZoneCap
        self.isWindowAlive = isWindowAlive
        self.terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.evict(pid: app.processIdentifier)
        }
    }

    deinit {
        if let observer = terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func record(window: AXWindow, zoneID: UUID) {
        var list = byZone[zoneID] ?? []
        list.removeAll { CFEqual($0.element, window.element) }
        list.insert(Entry(element: window.element, pid: window.pid), at: 0)
        if list.count > perZoneCap {
            list = Array(list.prefix(perZoneCap))
        }
        byZone[zoneID] = list
    }

    /// Most-recent window in `zoneID` that still exists. Walks the MRU,
    /// dropping entries for terminated processes and closed windows as it
    /// goes. Checking only the process left a window closed in a running app
    /// (one Terminal window of several) at the head of the list for good:
    /// the focus hotkey tried to raise it, failed, and never reached the
    /// live windows behind it.
    func mostRecentAliveWindow(in zoneID: UUID) -> AXWindow? {
        var list = byZone[zoneID] ?? []
        while let entry = list.first {
            if isWindowAlive(entry.element, entry.pid) {
                byZone[zoneID] = list
                return AXWindow(element: entry.element, pid: entry.pid)
            }
            list.removeFirst()
        }
        byZone[zoneID] = list
        return nil
    }

    /// The production `isWindowAlive`: the process is running and the
    /// window's AX element has not been destroyed.
    static func windowIsAlive(_ element: AXUIElement, pid: pid_t) -> Bool {
        guard NSRunningApplication(processIdentifier: pid) != nil else { return false }
        var role: AnyObject?
        let result = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        return !elementIsGone(result)
    }

    /// Only `.invalidUIElement` means the window no longer exists. A busy
    /// app (`.cannotComplete`), missing AX trust (`.apiDisabled`) and the
    /// like say nothing about the window, so its entry is kept.
    static func elementIsGone(_ result: AXError) -> Bool {
        result == .invalidUIElement
    }

    /// Raises the window via `kAXRaiseAction` and activates its app.
    @discardableResult
    func raise(_ window: AXWindow) -> Bool {
        let raised = AXUIElementPerformAction(window.element, kAXRaiseAction as CFString) == .success
        let activated = NSRunningApplication(processIdentifier: window.pid)?.activate() ?? false
        if !raised {
            log.notice("AXRaise failed for pid=\(window.pid, privacy: .public)")
        }
        return raised && activated
    }

    /// Drops every entry across all zones whose pid matches. Used when an
    /// app terminates and on demand for dead-pid cleanup.
    func evict(pid: pid_t) {
        for (zoneID, entries) in byZone {
            let filtered = entries.filter { $0.pid != pid }
            byZone[zoneID] = filtered
        }
    }

    /// Test hook — exposes the count for assertions without leaking entry
    /// internals.
    func count(in zoneID: UUID) -> Int {
        byZone[zoneID]?.count ?? 0
    }
}
