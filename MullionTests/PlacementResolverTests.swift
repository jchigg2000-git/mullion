import AppKit
import XCTest
@testable import Mullion

/// `PlacementResolver` drives auto-restore: an explicit `AppRule` wins, then
/// the `LearnedPlacement` for this display, then nothing. A rule only counts
/// when its display predicate matches and its zone still exists. Also covers
/// `AppRuleStore.profile(forBundleID:on:)` first-match semantics.
@MainActor
final class PlacementResolverTests: XCTestCase {

    private let bundleID = "com.example.app"

    private func tempURL(_ prefix: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mullion-\(prefix)-test-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func screen() throws -> NSScreen {
        guard let screen = NSScreen.screens.first else {
            throw XCTSkip("No screen attached")
        }
        return screen
    }

    private let ruleZone = Zone(name: "Rule", x: 0, y: 0, width: 0.5, height: 1)
    private let learnedZone = Zone(name: "Learned", x: 0.5, y: 0, width: 0.5, height: 1)

    private struct Fixture {
        let rules: AppRuleStore
        let history: WindowHistoryStore
        let resolver: PlacementResolver
    }

    private func fixture() -> Fixture {
        let layout = Layout(id: UUID(), name: "Halves",
                            zones: [ruleZone, learnedZone],
                            displayPredicate: .anyDisplay)
        let layouts = LayoutStore(url: tempURL("layouts"), defaults: [layout])
        let rules = AppRuleStore(url: tempURL("app-rules"))
        let history = WindowHistoryStore(url: tempURL("window-history"))
        return Fixture(rules: rules, history: history,
                       resolver: PlacementResolver(ruleStore: rules, historyStore: history,
                                                   layoutStore: layouts))
    }

    func test_matchingRule_beatsLearnedPlacement() throws {
        let screen = try screen()
        let f = fixture()
        f.history.record(bundleID: bundleID, displayUUID: DisplayRegistry.uuid(for: screen),
                         zoneID: learnedZone.id)
        f.rules.upsert(AppRule(bundleID: bundleID, preferredZoneID: ruleZone.id))

        XCTAssertEqual(f.resolver.resolveZone(bundleID: bundleID, on: screen)?.id, ruleZone.id)
    }

    func test_ruleForOtherDisplay_fallsThroughToLearnedPlacement() throws {
        let screen = try screen()
        let f = fixture()
        f.history.record(bundleID: bundleID, displayUUID: DisplayRegistry.uuid(for: screen),
                         zoneID: learnedZone.id)
        f.rules.upsert(AppRule(bundleID: bundleID,
                               displayPredicate: .specificDisplay(uuid: "other"),
                               preferredZoneID: ruleZone.id))

        XCTAssertEqual(f.resolver.resolveZone(bundleID: bundleID, on: screen)?.id, learnedZone.id)
    }

    func test_ruleWithMissingZone_fallsThroughToLearnedPlacement() throws {
        let screen = try screen()
        let f = fixture()
        f.history.record(bundleID: bundleID, displayUUID: DisplayRegistry.uuid(for: screen),
                         zoneID: learnedZone.id)
        f.rules.upsert(AppRule(bundleID: bundleID, preferredZoneID: UUID()))

        XCTAssertEqual(f.resolver.resolveZone(bundleID: bundleID, on: screen)?.id, learnedZone.id)
    }

    func test_noRuleAndNoHistory_returnsNil() throws {
        let screen = try screen()
        let f = fixture()
        f.rules.upsert(AppRule(bundleID: "com.example.other", preferredZoneID: ruleZone.id))

        XCTAssertNil(f.resolver.resolveZone(bundleID: bundleID, on: screen))
    }

    // MARK: AppRuleStore.profile

    func test_profile_returnsFirstMatchingRulesProfile() throws {
        let screen = try screen()
        let rules = AppRuleStore(url: tempURL("app-rules"))
        rules.upsert(AppRule(bundleID: bundleID,
                             displayPredicate: .specificDisplay(uuid: "other"),
                             preferredZoneID: UUID(),
                             compatibilityProfile: .systemWindowManager))
        rules.upsert(AppRule(bundleID: bundleID, preferredZoneID: UUID(),
                             compatibilityProfile: .aggressive))
        rules.upsert(AppRule(bundleID: bundleID, preferredZoneID: UUID(),
                             compatibilityProfile: .systemWindowManager))

        XCTAssertEqual(rules.profile(forBundleID: bundleID, on: screen), .aggressive)
    }

    func test_profile_defaultsToStandardWhenNoRuleMatches() throws {
        let screen = try screen()
        let rules = AppRuleStore(url: tempURL("app-rules"))
        rules.upsert(AppRule(bundleID: "com.example.other", preferredZoneID: UUID(),
                             compatibilityProfile: .aggressive))
        rules.upsert(AppRule(bundleID: bundleID,
                             displayPredicate: .specificDisplay(uuid: "other"),
                             preferredZoneID: UUID(),
                             compatibilityProfile: .aggressive))

        XCTAssertEqual(rules.profile(forBundleID: bundleID, on: screen), .standard)
    }
}
