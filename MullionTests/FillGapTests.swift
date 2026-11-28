import XCTest
@testable import Mullion

/// Covers the editor's "Fill width" / "Fill height" gap search
/// (`LayoutEditorModel.gap(for:in:axis:)`): perpendicular-overlap filter,
/// interval merge, 1% minimum gap, centre-containing gap preferred over the
/// largest.
@MainActor
final class FillGapTests: XCTestCase {

    private let accuracy = 1e-9

    private func zone(x: Double, y: Double, width: Double, height: Double) -> Zone {
        Zone(name: "z", x: x, y: y, width: width, height: height)
    }

    private func gap(_ zone: Zone,
                     _ siblings: [Zone],
                     _ axis: LayoutEditorModel.FillAxis = .horizontal) -> (start: Double, length: Double)? {
        LayoutEditorModel.gap(for: zone, in: [zone] + siblings, axis: axis)
    }

    private func assertGap(_ result: (start: Double, length: Double)?,
                           start: Double, length: Double,
                           file: StaticString = #filePath, line: UInt = #line) {
        guard let result else {
            XCTFail("expected a gap, got nil", file: file, line: line)
            return
        }
        XCTAssertEqual(result.start, start, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(result.length, length, accuracy: accuracy, file: file, line: line)
    }

    func test_horizontal_zoneBetweenTwoSiblings_fillsExactlyTheGap() {
        let target = zone(x: 0.4, y: 0, width: 0.1, height: 1)
        let left = zone(x: 0, y: 0, width: 0.25, height: 1)
        let right = zone(x: 0.75, y: 0, width: 0.25, height: 1)
        assertGap(gap(target, [left, right]), start: 0.25, length: 0.5)
    }

    func test_siblingsOutsideThePerpendicularBand_areIgnored() {
        // Top half; the full-width sibling sits in the bottom half and only
        // touches the band's edge, so it must not block the fill.
        let target = zone(x: 0.3, y: 0, width: 0.2, height: 0.5)
        let below = zone(x: 0, y: 0.5, width: 1, height: 0.5)
        assertGap(gap(target, [below]), start: 0, length: 1)
    }

    func test_fullyCoveredBand_returnsNil() {
        let target = zone(x: 0.2, y: 0, width: 0.1, height: 1)
        let left = zone(x: 0, y: 0, width: 0.5, height: 1)
        let right = zone(x: 0.5, y: 0, width: 0.5, height: 1)
        XCTAssertNil(gap(target, [left, right]))
    }

    func test_gapUnderOnePercent_returnsNil() {
        let target = zone(x: 0.2, y: 0, width: 0.1, height: 1)
        let left = zone(x: 0, y: 0, width: 0.495, height: 1)
        let right = zone(x: 0.5, y: 0, width: 0.5, height: 1)
        XCTAssertNil(gap(target, [left, right]))
    }

    func test_twoGaps_prefersTheOneContainingTheZoneCentre() {
        // Gaps: [0, 0.2] and [0.3, 0.8]. Centre 0.1 sits in the smaller one.
        let target = zone(x: 0.05, y: 0, width: 0.1, height: 1)
        let middle = zone(x: 0.2, y: 0, width: 0.1, height: 1)
        let right = zone(x: 0.8, y: 0, width: 0.2, height: 1)
        assertGap(gap(target, [middle, right]), start: 0, length: 0.2)
    }

    func test_centreInNoGap_fallsBackToTheLargest() {
        // Gaps: [0, 0.1], [0.4, 0.5], [0.6, 1]. Centre 0.2 is inside a sibling.
        let target = zone(x: 0.15, y: 0, width: 0.1, height: 1)
        let wide = zone(x: 0.1, y: 0, width: 0.3, height: 1)
        let narrow = zone(x: 0.5, y: 0, width: 0.1, height: 1)
        assertGap(gap(target, [wide, narrow]), start: 0.6, length: 0.4)
    }

    func test_verticalAxis_mirrorsHorizontal() {
        let target = zone(x: 0, y: 0.4, width: 1, height: 0.1)
        let top = zone(x: 0, y: 0, width: 1, height: 0.25)
        let bottom = zone(x: 0, y: 0.75, width: 1, height: 0.25)
        assertGap(gap(target, [top, bottom], .vertical), start: 0.25, length: 0.5)

        // A sibling beside the zone (no X overlap) is ignored vertically.
        let narrow = zone(x: 0, y: 0.2, width: 0.5, height: 0.1)
        let beside = zone(x: 0.5, y: 0, width: 0.5, height: 1)
        assertGap(gap(narrow, [beside], .vertical), start: 0, length: 1)

        // Fully covered column returns nil.
        let full = [zone(x: 0, y: 0, width: 1, height: 0.5),
                    zone(x: 0, y: 0.5, width: 1, height: 0.5)]
        XCTAssertNil(gap(target, full, .vertical))
    }
}
