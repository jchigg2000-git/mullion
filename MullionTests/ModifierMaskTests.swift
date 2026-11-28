import CoreGraphics
import XCTest
@testable import Mullion

/// `ModifierMask.isSatisfied(by:)` matches the exact bitmask of the four
/// interesting modifiers. That is what keeps the drag gesture (⌃) from
/// firing while the grid gesture (⌃⌥) is held. Also covers the legacy
/// `settings.json` decode that predates the modifier fields.
final class ModifierMaskTests: XCTestCase {

    func test_control_satisfiedByControlAlone_notByControlOption() {
        XCTAssertTrue(ModifierMask.control.isSatisfied(by: [.maskControl]))
        XCTAssertFalse(ModifierMask.control.isSatisfied(by: [.maskControl, .maskAlternate]))
    }

    func test_controlOption_requiresBothBits() {
        XCTAssertTrue(ModifierMask.controlOption.isSatisfied(by: [.maskControl, .maskAlternate]))
        XCTAssertFalse(ModifierMask.controlOption.isSatisfied(by: [.maskControl]))
        XCTAssertFalse(ModifierMask.controlOption.isSatisfied(by: [.maskAlternate]))
        XCTAssertFalse(ModifierMask.controlOption.isSatisfied(
            by: [.maskControl, .maskAlternate, .maskShift]))
    }

    func test_capsLockAndFn_doNotDisqualifyMatch() {
        XCTAssertTrue(ModifierMask.control.isSatisfied(by: [.maskControl, .maskAlphaShift]))
        XCTAssertTrue(ModifierMask.control.isSatisfied(by: [.maskControl, .maskSecondaryFn]))
        XCTAssertTrue(ModifierMask.controlOption.isSatisfied(
            by: [.maskControl, .maskAlternate, .maskAlphaShift, .maskSecondaryFn]))
    }

    func test_none_satisfiedOnlyByNoInterestingModifiers() {
        XCTAssertTrue(ModifierMask.none.isSatisfied(by: []))
        XCTAssertTrue(ModifierMask.none.isSatisfied(by: [.maskAlphaShift]))
        XCTAssertFalse(ModifierMask.none.isSatisfied(by: [.maskControl]))
        XCTAssertFalse(ModifierMask.none.isSatisfied(by: [.maskCommand]))
    }

    func test_everyCase_isSatisfiedByItsOwnRequiredFlags() {
        for mask in ModifierMask.allCases {
            XCTAssertTrue(mask.isSatisfied(by: mask.requiredFlags), "\(mask)")
        }
    }

    func test_legacySettingsWithoutModifiers_decodeToDefaults() throws {
        let json = Data(#"{"version":1,"autoRestoreEnabled":true}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(settings.version, 1)
        XCTAssertTrue(settings.autoRestoreEnabled)
        XCTAssertEqual(settings.dragSnapModifier, .control)
        XCTAssertEqual(settings.gridModifier, .controlOption)
    }
}
