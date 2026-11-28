import XCTest
@testable import Mullion

/// CRUD round-trips for `AppRuleStore` and `WorkspaceStore`: upsert replaces
/// by id and appends new ids, remove drops only the given id, and a flushed
/// edit is visible to a fresh store on the same file.
@MainActor
final class RuleAndWorkspaceStoreTests: XCTestCase {

    private func tempURL(_ prefix: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mullion-\(prefix)-test-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // MARK: AppRuleStore

    func test_appRuleStore_upsertReplacesByIDAndAppends() {
        let store = AppRuleStore(url: tempURL("app-rules"))
        let first = AppRule(bundleID: "com.example.a", preferredZoneID: UUID())
        let second = AppRule(bundleID: "com.example.b", preferredZoneID: UUID(),
                             compatibilityProfile: .aggressive)
        store.upsert(first)
        store.upsert(second)

        var edited = first
        edited.displayPredicate = .aspectRatioAtLeast(min: 2)
        store.upsert(edited)

        XCTAssertEqual(store.rules, [edited, second])
    }

    func test_appRuleStore_removeDropsOnlyThatID() {
        let store = AppRuleStore(url: tempURL("app-rules"))
        let keep = AppRule(bundleID: "com.example.keep", preferredZoneID: UUID())
        let drop = AppRule(bundleID: "com.example.drop", preferredZoneID: UUID())
        store.upsert(keep)
        store.upsert(drop)

        store.remove(ruleWithID: drop.id)

        XCTAssertEqual(store.rules, [keep])
    }

    func test_appRuleStore_flushThenReload_roundTrips() {
        let url = tempURL("app-rules")
        let store = AppRuleStore(url: url)
        store.upsert(AppRule(bundleID: "com.example.a",
                             displayPredicate: .specificDisplay(uuid: "DISPLAY-1"),
                             preferredZoneID: UUID(),
                             compatibilityProfile: .aggressive))
        store.upsert(AppRule(bundleID: "com.example.b", preferredZoneID: UUID()))
        store.flushPendingWrites()

        let reloaded = AppRuleStore(url: url)
        XCTAssertEqual(reloaded.rules, store.rules)
        XCTAssertEqual(reloaded.rules.count, 2)
    }

    // MARK: WorkspaceStore

    private func workspace(_ name: String, zone: UUID = UUID()) -> Workspace {
        Workspace(name: name,
                  capturedAt: Date(timeIntervalSince1970: 1_700_000_000),
                  items: [WorkspaceItem(bundleID: "com.example.\(name)",
                                        windowTitle: "Window",
                                        capturedAXFrame: CGRect(x: 10, y: 20, width: 300, height: 400),
                                        displayUUID: "DISPLAY-1",
                                        zoneID: zone)])
    }

    func test_workspaceStore_upsertReplacesByIDAndAppends() {
        let store = WorkspaceStore(url: tempURL("workspaces"))
        let first = workspace("first")
        let second = workspace("second")
        store.upsert(first)
        store.upsert(second)

        var edited = first
        edited.name = "first-renamed"
        edited.arrangementID = UUID()
        store.upsert(edited)

        XCTAssertEqual(store.workspaces, [edited, second])
    }

    func test_workspaceStore_removeDropsOnlyThatID() {
        let store = WorkspaceStore(url: tempURL("workspaces"))
        let keep = workspace("keep")
        let drop = workspace("drop")
        store.upsert(keep)
        store.upsert(drop)

        store.remove(workspaceWithID: drop.id)

        XCTAssertEqual(store.workspaces, [keep])
    }

    func test_workspaceStore_flushThenReload_roundTrips() {
        let url = tempURL("workspaces")
        let store = WorkspaceStore(url: url)
        var pinned = workspace("pinned")
        pinned.arrangementID = UUID()
        store.upsert(pinned)
        store.upsert(workspace("loose"))
        store.flushPendingWrites()

        let reloaded = WorkspaceStore(url: url)
        XCTAssertEqual(reloaded.workspaces, store.workspaces)
        XCTAssertEqual(reloaded.workspaces.count, 2)
    }
}
