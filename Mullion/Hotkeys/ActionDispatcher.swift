import AppKit
import os

/// Orchestrates a single hotkey trigger.
///
/// `.snap` path: focused window → next zone in cycle → screen → frame →
/// mover → history + FocusIndex writeback.
///
/// `.focus` path: next zone in cycle → FocusIndex MRU → raise. The focus
/// cycle is keyed by binding alone (not by current window) because the
/// user is rotating through zones, not through windows.
/// Closure type for the bindings provider — declared as a typealias so
/// `@escaping` and `@MainActor` can co-exist on the parameter (Swift 5.10
/// doesn't accept the two attribute keywords together inline).
typealias BindingsProvider = @MainActor () -> [HotkeyBinding]

@MainActor
final class ActionDispatcher {
    private let log = Logger(subsystem: "com.mullion.Mullion", category: "dispatcher")
    private let layoutStore: LayoutStore
    private let bindingsProvider: BindingsProvider
    private let mover: any WindowMover
    private let history: WindowHistoryStore?
    private let focusIndex: FocusIndex

    /// Invoked on the main thread when a chord fires but AX trust is missing.
    /// Without this, every guard in `handle` exits silently and the user sees
    /// dead keys with no signal — most often after a rebuild revokes trust.
    var onAccessibilityRequired: (@MainActor () -> Void)?

    /// Keyed on the window's AX element (hashed and compared with
    /// CFHash/CFEqual), as DECISIONS.md's "independent cycle position per
    /// window" records. It used to be `"pid:title"`, so two windows of one
    /// app with the same title (Finder, terminals) shared one cycle, and a
    /// window whose title changed (a browser switching tabs) started over.
    private struct CycleKey: Hashable {
        let window: AXUIElement
        let bindingID: UUID
    }
    private var snapCycleState: [CycleKey: Int] = [:]
    /// Elements keep their app's AX connection alive, and closed windows
    /// never announce themselves here, so the table is bounded: past this
    /// many (window, binding) pairs it starts over, which only means the
    /// next press of a cycle binding begins at its first zone.
    static let snapCycleCapacity = 64
    private var focusCycleState: [UUID: Int] = [:]

    private let appRuleStore: AppRuleStore?

    init(layoutStore: LayoutStore,
         bindingsProvider: @escaping BindingsProvider,
         mover: any WindowMover = ChainedWindowMover.default,
         history: WindowHistoryStore? = nil,
         focusIndex: FocusIndex = FocusIndex(),
         appRuleStore: AppRuleStore? = nil) {
        self.layoutStore = layoutStore
        self.bindingsProvider = bindingsProvider
        self.mover = mover
        self.history = history
        self.focusIndex = focusIndex
        self.appRuleStore = appRuleStore
    }

    func handle(bindingID: UUID) {
        log.debug("dispatch begin binding=\(bindingID, privacy: .public)")

        guard AccessibilityGate.shared.isTrusted else {
            log.notice("dispatch aborted: AX trust missing; surfacing onboarding")
            onAccessibilityRequired?()
            return
        }

        guard let binding = bindingsProvider().first(where: { $0.id == bindingID }) else {
            log.debug("dispatch aborted: no binding for id")
            return
        }
        guard !binding.targets.isEmpty else {
            log.debug("dispatch aborted: binding has no targets")
            return
        }

        switch binding.role {
        case .snap:
            handleSnap(binding: binding)
        case .focus:
            handleFocus(binding: binding)
        }
    }

    // MARK: Snap

    private func handleSnap(binding: HotkeyBinding) {
        guard let window = FocusedWindow.current() else {
            log.debug("snap aborted: no focused window")
            return
        }

        let index = advanceSnapCycle(for: window, bindingID: binding.id, count: binding.targets.count)
        guard binding.targets.indices.contains(index) else {
            log.debug("snap aborted: cycle index out of range")
            return
        }
        snap(window: window, toZoneID: binding.targets[index])
    }

    /// Public entry for ⌥⌃1..⌥⌃0: snap focused window into the Nth zone of
    /// whichever layout's displayPredicate matches the screen the focused
    /// window currently occupies. `index1Based` is 1-based; 10 maps to the
    /// physical "0" key on the number row.
    func snapByIndex(_ index1Based: Int) {
        guard AccessibilityGate.shared.isTrusted else {
            log.notice("snapByIndex aborted: AX trust missing; surfacing onboarding")
            onAccessibilityRequired?()
            return
        }
        guard let window = FocusedWindow.current() else {
            log.debug("snapByIndex aborted: no focused window")
            return
        }
        guard let axFrame = window.axFrame,
              let appKitFrame = Geometry.axToAppKit(axFrame),
              let screen = Geometry.screen(containingAppKitRect: appKitFrame)
        else {
            log.debug("snapByIndex aborted: could not resolve focused window screen")
            return
        }
        let screenUUID = DisplayRegistry.uuid(for: screen)
        let aspect = Double(screen.frame.width / screen.frame.height)
        guard let layout = layoutStore.layout(forScreenUUID: screenUUID, aspectRatio: aspect) else {
            log.debug("snapByIndex aborted: no layout matches current screen (aspect=\(aspect, privacy: .public))")
            return
        }
        let zoneIdx = index1Based - 1
        guard layout.zones.indices.contains(zoneIdx) else {
            // A no-op here looks identical to a dead hotkey. Say which layout
            // answered and how many zones it has, at notice level, so the next
            // person does not go hunting for a broken key binding.
            log.notice("snapByIndex: no zone \(index1Based, privacy: .public) — layout '\(layout.name, privacy: .public)' on '\(screen.localizedName, privacy: .public)' has \(layout.zones.count, privacy: .public) zone(s)")
            return
        }
        snap(window: window, toZoneID: layout.zones[zoneIdx].id)
    }

    /// Public one-shot entry: snap the focused window into a specific zone.
    /// Used by menu-bar clicks where there's no hotkey binding and no cycle.
    /// Re-checks AX trust because callers outside `handle(bindingID:)` aren't
    /// gated.
    func snap(toZoneID zoneID: UUID) {
        guard AccessibilityGate.shared.isTrusted else {
            log.notice("snap aborted: AX trust missing; surfacing onboarding")
            onAccessibilityRequired?()
            return
        }
        guard let window = FocusedWindow.current() else {
            log.debug("snap aborted: no focused window")
            return
        }
        snap(window: window, toZoneID: zoneID)
    }

    private func snap(window: AXWindow, toZoneID zoneID: UUID) {
        guard let zone = layoutStore.zone(withID: zoneID) else {
            log.debug("snap aborted: zone not found")
            return
        }

        // AXWindow.axFrame is in AX (top-left global) coordinates. Convert to
        // AppKit to find the right NSScreen.
        guard let axFrame = window.axFrame,
              let appKitFrame = Geometry.axToAppKit(axFrame),
              let screen = Geometry.screen(containingAppKitRect: appKitFrame)
        else {
            log.debug("snap aborted: could not resolve window frame or screen")
            return
        }

        let layout = layoutStore.layout(containingZoneID: zoneID)
        let targetAppKit = FrameResolver.appKitFrame(for: zone, in: layout, on: screen)
        guard let targetAX = Geometry.appKitToAX(targetAppKit) else {
            log.debug("snap aborted: target frame conversion failed")
            return
        }

        let profile: CompatProfile
        if let bundleID = window.bundleIdentifier {
            profile = appRuleStore?.profile(forBundleID: bundleID, on: screen) ?? .standard
        } else {
            profile = .standard
        }
        let landed = mover.move(window, to: targetAX, profile: profile)
        if !landed {
            log.debug("snap did not land near target for pid=\(window.pid, privacy: .public) zone=\(zone.name, privacy: .public) profile=\(profile.rawValue, privacy: .public)")
        }
        SnapRecorder(history: history, focusIndex: focusIndex).record(
            window: window,
            bundleID: window.bundleIdentifier,
            screenUUID: DisplayRegistry.uuid(for: screen),
            zoneID: zone.id
        )
    }

    // MARK: Focus

    private func handleFocus(binding: HotkeyBinding) {
        let index = advanceFocusCycle(bindingID: binding.id, count: binding.targets.count)
        guard binding.targets.indices.contains(index) else { return }
        let zoneID = binding.targets[index]

        guard let window = focusIndex.mostRecentAliveWindow(in: zoneID) else {
            log.debug("focus: no recorded window in zone \(zoneID, privacy: .public)")
            return
        }
        focusIndex.raise(window)
    }

    // MARK: Cycle bookkeeping

    /// Index into `count` targets for this press of `bindingID` on `window`.
    /// Internal for tests.
    func advanceSnapCycle(for window: AXWindow, bindingID: UUID, count: Int) -> Int {
        guard count > 0 else { return -1 }
        if count == 1 { return 0 }
        let key = CycleKey(window: window.element, bindingID: bindingID)
        let next: Int
        if let current = snapCycleState[key] {
            next = (current + 1) % count
        } else {
            next = 0
            if snapCycleState.count >= Self.snapCycleCapacity {
                snapCycleState.removeAll()
            }
        }
        snapCycleState[key] = next
        return next
    }

    /// Test hook: how many (window, binding) cycle positions are held.
    var snapCycleStateCount: Int { snapCycleState.count }

    private func advanceFocusCycle(bindingID: UUID, count: Int) -> Int {
        guard count > 0 else { return -1 }
        if count == 1 { return 0 }
        let next: Int
        if let current = focusCycleState[bindingID] {
            next = (current + 1) % count
        } else {
            next = 0
        }
        focusCycleState[bindingID] = next
        return next
    }
}
