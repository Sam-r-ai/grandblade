import XCTest
@testable import GrandBladeCore

final class MicPolicyTests: XCTestCase {
    private let builtIn = MicInput(uid: "b", name: "iPhone Microphone", kind: .builtIn)
    private let usb = MicInput(uid: "u", name: "DJI Mic 3", kind: .usb)
    private let wired = MicInput(uid: "w", name: "Headset", kind: .wired)
    private let airpods = MicInput(uid: "a", name: "AirPods", kind: .bluetooth)
    private let odd = MicInput(uid: "o", name: "Thing", kind: .other)

    func testUsbBeatsWiredBeatsBuiltIn() {
        XCTAssertEqual(MicPolicy.pick(inputs: [builtIn, wired, usb], savedUID: nil), usb)
        XCTAssertEqual(MicPolicy.pick(inputs: [builtIn, wired], savedUID: nil), wired)
        XCTAssertEqual(MicPolicy.pick(inputs: [builtIn], savedUID: nil), builtIn)
    }

    func testBluetoothIsNeverPickedAutomatically() {
        XCTAssertEqual(MicPolicy.pick(inputs: [airpods, builtIn], savedUID: nil), builtIn)
        XCTAssertNil(MicPolicy.pick(inputs: [airpods, odd], savedUID: nil))
    }

    func testSavedChoiceWinsEvenBluetooth() {
        XCTAssertEqual(MicPolicy.pick(inputs: [builtIn, usb, airpods], savedUID: "a"), airpods)
        XCTAssertEqual(MicPolicy.pick(inputs: [builtIn, usb], savedUID: "b"), builtIn)
    }

    func testSavedChoiceThatIsGoneFallsBackToAutomatic() {
        XCTAssertEqual(MicPolicy.pick(inputs: [builtIn, usb], savedUID: "a"), usb)
    }

    func testEmptyListPicksNothing() {
        XCTAssertNil(MicPolicy.pick(inputs: [], savedUID: "a"))
    }

    func testPortTypeMapping() {
        XCTAssertEqual(MicPolicy.kind(forPortType: "USBAudio"), .usb)
        XCTAssertEqual(MicPolicy.kind(forPortType: "MicrophoneWired"), .wired)
        XCTAssertEqual(MicPolicy.kind(forPortType: "BluetoothHFP"), .bluetooth)
        XCTAssertEqual(MicPolicy.kind(forPortType: "BluetoothLE"), .bluetooth)
        XCTAssertEqual(MicPolicy.kind(forPortType: "MicrophoneBuiltIn"), .builtIn)
        XCTAssertEqual(MicPolicy.kind(forPortType: "BluetoothA2DP"), .other)
        XCTAssertEqual(MicPolicy.kind(forPortType: ""), .other)
    }

    func testShortName() {
        XCTAssertEqual(MicPolicy.shortName("iPhone Microphone"), "iPhone")
        XCTAssertEqual(MicPolicy.shortName("DJI Mic 3"), "DJI Mic 3")
        XCTAssertEqual(MicPolicy.shortName("A Very Long Microphone Name"), "A Very Long\u{2026}")
        XCTAssertEqual(MicPolicy.shortName("   "), "Mic")
    }
}
