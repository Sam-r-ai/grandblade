import XCTest
@testable import GrandBladeCore

final class LightPresetsTests: XCTestCase {
    func testDefaultIsWhatAFreshInstallGets() {
        let changed = LightSettings(isOn: true, brightness: 0.3, warmth: 0.8, ringInset: 0.25, swatchId: "rose")
        let result = LightPresets.apply(.standard, to: changed)
        var expected = LightSettings.default
        expected.isOn = true
        XCTAssertEqual(result, expected)
    }

    func testPresetsStayInsideTheSliderRanges() {
        for preset in LightPreset.allCases {
            let look = LightPresets.look(preset)
            XCTAssertEqual(look, look.clamped(), "\(preset)")
        }
    }

    func testWarmIsWarmAndBrightSoftIsDimmerAndSmaller() {
        let warm = LightPresets.look(.warm)
        let soft = LightPresets.look(.soft)
        let base = LightSettings.default
        XCTAssertLessThan(warm.warmth, 0)
        XCTAssertGreaterThanOrEqual(warm.brightness, 0.9)
        XCTAssertGreaterThan(warm.ringColor.red, warm.ringColor.blue)
        XCTAssertLessThan(soft.brightness, base.brightness)
        XCTAssertEqual(soft.warmth, 0)
        XCTAssertLessThan(soft.ringInset, base.ringInset)
        XCTAssertNil(warm.swatchId)
        XCTAssertNil(soft.swatchId)
    }

    func testApplyingKeepsTheOnOffState() {
        XCTAssertFalse(LightPresets.apply(.warm, to: LightSettings(isOn: false)).isOn)
        XCTAssertTrue(LightPresets.apply(.warm, to: LightSettings(isOn: true)).isOn)
    }

    func testEmptyMineSavesCurrentWithoutTheOnState() {
        let current = LightSettings(isOn: true, brightness: 0.4, warmth: 0.2, ringInset: 0.2, swatchId: "mint")
        switch LightPresets.tapMine(saved: nil, current: current) {
        case .saved(let stored):
            XCTAssertFalse(stored.isOn)
            XCTAssertEqual(stored.brightness, 0.4)
            XCTAssertEqual(stored.swatchId, "mint")
        case .applied:
            XCTFail("an empty slot saves")
        }
    }

    func testFilledMineAppliesAndKeepsTheOnState() {
        let mine = LightSettings(isOn: false, brightness: 0.4, warmth: 0.2, ringInset: 0.2, swatchId: nil)
        switch LightPresets.tapMine(saved: mine, current: LightSettings(isOn: true)) {
        case .applied(let next):
            XCTAssertTrue(next.isOn)
            XCTAssertEqual(next.brightness, 0.4)
            XCTAssertEqual(next.ringInset, 0.2)
        case .saved:
            XCTFail("a filled slot applies")
        }
    }

    func testOverwriteMineReplacesTheSlot() {
        let current = LightSettings(isOn: true, brightness: 0.25, warmth: -0.3, ringInset: 0.05, swatchId: nil)
        let stored = LightPresets.overwriteMine(current: current)
        XCTAssertFalse(stored.isOn)
        XCTAssertEqual(stored.brightness, 0.25)
        XCTAssertEqual(stored.ringInset, 0.05)
    }

    func testMineSurvivesAJSONRoundTrip() throws {
        let mine = LightPresets.overwriteMine(current: LightSettings(isOn: true, brightness: 0.33, warmth: 0.5, ringInset: 0.2, swatchId: "cool"))
        let data = try JSONEncoder().encode(mine)
        XCTAssertEqual(try JSONDecoder().decode(LightSettings.self, from: data), mine)
    }

    func testMatchesIgnoresOnOffAndTinyDifferences() {
        let look = LightPresets.look(.soft)
        var other = look
        other.isOn = true
        other.brightness += 0.001
        XCTAssertTrue(LightPresets.matches(look, other))
        other.brightness += 0.1
        XCTAssertFalse(LightPresets.matches(look, other))
        XCTAssertFalse(LightPresets.matches(LightPresets.look(.warm), LightPresets.look(.standard)))
    }
}
