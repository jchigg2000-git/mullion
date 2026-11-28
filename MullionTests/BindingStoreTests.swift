import XCTest
@testable import Mullion

/// Regression cover for `BindingStore`'s snap-binding slot logic. Keying the
/// slot on `targets` instead of `shortcutName` used to leave a duplicate
/// binding under the same name, which `HotkeyManager.register` then
/// double-registered.
@MainActor
final class BindingStoreTests: XCTestCase {

    private var tempURL: URL!

    override func setUp() {
        super.setUp()
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mullion-bindings-test-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempURL)
        super.tearDown()
    }

    func test_setSnapBinding_twiceWithSameName_keepsOneBindingAndItsID() throws {
        let store = BindingStore(url: tempURL)
        let oldZone = UUID()
        let newZone = UUID()

        store.setSnapBinding(forZoneID: oldZone, shortcutName: "snapZone1")
        let originalID = try XCTUnwrap(store.bindings.first?.id)

        store.setSnapBinding(forZoneID: newZone, shortcutName: "snapZone1")

        XCTAssertEqual(store.bindings.count, 1)
        let binding = try XCTUnwrap(store.bindings.first)
        XCTAssertEqual(binding.id, originalID)
        XCTAssertEqual(binding.targets, [newZone])
        XCTAssertEqual(binding.role, .snap)
    }

    func test_removeSnapBinding_removesOnlyThatSnapSlot() {
        let store = BindingStore(url: tempURL)
        let zone = UUID()
        let other = UUID()
        let cycle = HotkeyBinding(shortcutName: "cycleLeft", targets: [zone, other], role: .snap)
        let focus = HotkeyBinding(shortcutName: "focusZone1", targets: [zone], role: .focus)
        store.upsert(cycle)
        store.upsert(focus)
        store.setSnapBinding(forZoneID: zone, shortcutName: "snapZone1")
        XCTAssertEqual(store.bindings.count, 3)

        store.removeSnapBinding(forZoneID: zone, shortcutName: "snapZone1")

        XCTAssertEqual(store.bindings, [cycle, focus])
    }

    func test_upsert_replacesByIDAndAppendsNewIDs() {
        let store = BindingStore(url: tempURL)
        let first = HotkeyBinding(shortcutName: "a", targets: [UUID()])
        let second = HotkeyBinding(shortcutName: "b", targets: [UUID()], role: .focus)
        store.upsert(first)
        store.upsert(second)

        var edited = first
        edited.shortcutName = "a-renamed"
        store.upsert(edited)

        XCTAssertEqual(store.bindings, [edited, second])
    }

    func test_remove_deletesOnlyTheGivenID() {
        let store = BindingStore(url: tempURL)
        let keep = HotkeyBinding(shortcutName: "keep", targets: [UUID()])
        let drop = HotkeyBinding(shortcutName: "drop", targets: [UUID()])
        store.upsert(keep)
        store.upsert(drop)

        store.remove(bindingWithID: drop.id)

        XCTAssertEqual(store.bindings, [keep])
    }

    func test_flushPendingWrites_persistsForAFreshStore() {
        let store = BindingStore(url: tempURL)
        store.setSnapBinding(forZoneID: UUID(), shortcutName: "snapZone1")
        store.upsert(HotkeyBinding(shortcutName: "focusZone1", targets: [UUID()], role: .focus))
        store.flushPendingWrites()

        let reloaded = BindingStore(url: tempURL)
        XCTAssertEqual(reloaded.bindings, store.bindings)
        XCTAssertEqual(reloaded.bindings.count, 2)
    }
}
