import XCTest
@testable import GrandBladeCore

// On macOS, XCTest pulls in ApplicationServices whose Quickdraw header declares a C
// `RGBColor`; pin the name to ours (the iOS app never sees the clash).
typealias RGBColor = GrandBladeCore.RGBColor

final class ModelsTests: XCTestCase {
    func testCameraFlipped() {
        XCTAssertEqual(CameraPosition.front.flipped, .back)
        XCTAssertEqual(CameraPosition.back.flipped, .front)
        XCTAssertEqual(CameraPosition.allCases.count, 2)
    }

    func testSegmentInfoDefaultsAndTrim() {
        let s = SegmentInfo(order: 0, fileName: "seg_1.mov", durationMs: 5000, camera: .front)
        XCTAssertEqual(s.trimStartMs, 0)
        XCTAssertEqual(s.trimEndMs, 5000)
        XCTAssertEqual(s.trimmedDurationMs, 5000)
        XCTAssertNil(s.beatId)
        let t = SegmentInfo(order: 0, fileName: "seg_1.mov", durationMs: 5000,
                            trimStartMs: 1000, trimEndMs: 4000, camera: .back)
        XCTAssertEqual(t.trimmedDurationMs, 3000)
        let bad = SegmentInfo(order: 0, fileName: "seg_1.mov", durationMs: 5000,
                              trimStartMs: 4000, trimEndMs: 1000, camera: .back)
        XCTAssertEqual(bad.trimmedDurationMs, 0)
    }

    func testSegmentInfoCodableRoundTrip() throws {
        let s = SegmentInfo(order: 2, fileName: "seg_3.mov", durationMs: 1234, trimStartMs: 10,
                            trimEndMs: 1000, camera: .back, beatId: UUID())
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(SegmentInfo.self, from: data), s)
        XCTAssertEqual(ProjectStatus.draft.rawValue, "draft")
    }
}

final class ProjectFilesTests: XCTestCase {
    func testConstantsAndNames() {
        XCTAssertEqual(ProjectFiles.exportFileName, "export.mp4")
        XCTAssertEqual(ProjectFiles.thumbnailFileName, "thumb.jpg")
        XCTAssertEqual(ProjectFiles.transcriptFileName, "transcript.json")
        XCTAssertEqual(ProjectFiles.segmentFileName(index: 12), "seg_12.mov")
        let id = UUID()
        XCTAssertEqual(ProjectFiles.folderPath(projectId: id), "projects/\(id.uuidString)")
    }

    func testSegmentIndexParsing() {
        XCTAssertEqual(ProjectFiles.segmentIndex(fromFileName: "seg_1.mov"), 1)
        XCTAssertEqual(ProjectFiles.segmentIndex(fromFileName: "seg_12.mov"), 12)
        XCTAssertEqual(ProjectFiles.segmentIndex(fromFileName: "seg_12.mp4"), 12)
        for bad in ["seg_0.mov", "seg_.mov", "seg_-1.mov", "seg_3.mp3", "export.mp4", "SEG_3.MOV",
                    "seg_3.MOV", "seg_3", "seg_3.mov.tmp", "xseg_3.mov", "seg_+3.mov", "seg_3a.mov",
                    "", "seg_99999999999999999999999.mov", "seg_ 3.mov"] {
            XCTAssertNil(ProjectFiles.segmentIndex(fromFileName: bad), bad)
        }
    }

    func testNextSegmentIndex() {
        XCTAssertEqual(ProjectFiles.nextSegmentIndex(existingFileNames: []), 1)
        XCTAssertEqual(ProjectFiles.nextSegmentIndex(existingFileNames: ["export.mp4", "thumb.jpg"]), 1)
        XCTAssertEqual(ProjectFiles.nextSegmentIndex(existingFileNames: ["seg_1.mov", "seg_5.mov", "seg_3.mp4"]), 6)
        XCTAssertEqual(ProjectFiles.nextSegmentIndex(existingFileNames: ["seg_0.mov"]), 1)
    }
}

final class StoragePolicyTests: XCTestCase {
    func testBoundaries() {
        XCTAssertEqual(StoragePolicy.status(freeBytes: 0), .blocked)
        XCTAssertEqual(StoragePolicy.status(freeBytes: -5), .blocked)
        XCTAssertEqual(StoragePolicy.status(freeBytes: 499_999_999), .blocked)
        XCTAssertEqual(StoragePolicy.status(freeBytes: 500_000_000), .low)
        XCTAssertEqual(StoragePolicy.status(freeBytes: 1_999_999_999), .low)
        XCTAssertEqual(StoragePolicy.status(freeBytes: 2_000_000_000), .ok)
        XCTAssertEqual(StoragePolicy.status(freeBytes: Int64.max), .ok)
    }
}

final class CountdownTests: XCTestCase {
    func testCycleAndLabels() {
        XCTAssertEqual(CountdownOption.off.next, .three)
        XCTAssertEqual(CountdownOption.three.next, .ten)
        XCTAssertEqual(CountdownOption.ten.next, .off)
        XCTAssertEqual(CountdownOption.allCases.map(\.label), ["Off", "3s", "10s"])
        XCTAssertEqual(CountdownOption.allCases.map(\.rawValue), [0, 3, 10])
    }
}

final class LightSettingsTests: XCTestCase {
    func assertColor(_ c: RGBColor, _ hex: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(c.hex, hex, file: file, line: line)
    }

    func testHexParsing() {
        let a = RGBColor(hex: "#FFB46B")
        let b = RGBColor(hex: "FFB46B")
        XCTAssertEqual(a, b)
        XCTAssertEqual(a?.red ?? 0, 1.0, accuracy: 1e-9)
        XCTAssertEqual(a?.green ?? 0, 180.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(RGBColor(hex: "ffb46b")?.hex, "#FFB46B")
        for bad in ["", "#", "FFF", "#FFF", "FFB46", "FFB46B0", "GGGGGG", "#FFB46G", "##FFB46B", "+FB46B", " FFB46B", "-FFFFF"] {
            XCTAssertNil(RGBColor(hex: bad), bad)
        }
    }

    func testHexRoundTripAndRounding() {
        XCTAssertEqual(RGBColor(hex: "#000000")?.hex, "#000000")
        XCTAssertEqual(RGBColor(hex: "#0A0B0C")?.hex, "#0A0B0C")
        XCTAssertEqual(RGBColor(red: 0.5, green: 0, blue: 1).hex, "#8000FF")
        XCTAssertEqual(RGBColor(red: 2, green: -1, blue: 0.5).hex, "#FF0080")
    }

    func testScaledAndLerp() {
        let c = RGBColor(red: 1, green: 0.5, blue: 0.2)
        XCTAssertEqual(c.scaled(by: 0.5), RGBColor(red: 0.5, green: 0.25, blue: 0.1))
        XCTAssertEqual(c.scaled(by: 3), RGBColor(red: 1, green: 1, blue: 0.6000000000000001))
        XCTAssertEqual(c.scaled(by: -1), RGBColor(red: 0, green: 0, blue: 0))
        let black = RGBColor(red: 0, green: 0, blue: 0)
        let white = RGBColor(red: 1, green: 1, blue: 1)
        XCTAssertEqual(RGBColor.lerp(black, white, 0.5), RGBColor(red: 0.5, green: 0.5, blue: 0.5))
        XCTAssertEqual(RGBColor.lerp(black, white, -4), black)
        XCTAssertEqual(RGBColor.lerp(black, white, 9), white)
    }

    func testSwatches() {
        XCTAssertEqual(LightSwatch.all.map(\.id), ["warm", "daylight", "cool", "rose", "lavender", "mint"])
        XCTAssertEqual(LightSwatch.all.map(\.name), ["Warm", "Daylight", "Cool", "Rose", "Lavender", "Mint"])
        XCTAssertEqual(LightSwatch.all.map { $0.color.hex },
                       ["#FFB46B", "#FFFFFF", "#CFE4FF", "#FFB3C7", "#D9C2FF", "#C2FFE0"])
        XCTAssertEqual(LightSwatch.swatch(id: "rose")?.name, "Rose")
        XCTAssertNil(LightSwatch.swatch(id: "nope"))
    }

    func testDefaults() {
        let d = LightSettings.default
        XCTAssertFalse(d.isOn)
        XCTAssertEqual(d.brightness, 1.0)
        XCTAssertEqual(d.warmth, 0)
        XCTAssertEqual(d.ringInset, 0.12)
        XCTAssertNil(d.swatchId)
        XCTAssertEqual(d, LightSettings())
    }

    func testWarmthBlend() {
        assertColor(LightSettings(warmth: -1).baseColor, "#FFB46B")
        assertColor(LightSettings(warmth: 0).baseColor, "#FFFFFF")
        assertColor(LightSettings(warmth: 1).baseColor, "#CFE4FF")
        // midpoints: 255 -> (255+180)/2 = 217.5 -> rounds to 218 (DA)
        assertColor(LightSettings(warmth: -0.5).baseColor, "#FFDAB5")
        // (255+207)/2=231 E7, (255+228)/2=241.5 -> F2, 255
        assertColor(LightSettings(warmth: 0.5).baseColor, "#E7F2FF")
        // out of range clamps
        assertColor(LightSettings(warmth: -7).baseColor, "#FFB46B")
        assertColor(LightSettings(warmth: 7).baseColor, "#CFE4FF")
    }

    func testSwatchOverridesWarmthAndInvalidFallsBack() {
        let s = LightSettings(warmth: 1, swatchId: "rose")
        assertColor(s.baseColor, "#FFB3C7")
        let bad = LightSettings(warmth: 1, swatchId: "bogus")
        assertColor(bad.baseColor, "#CFE4FF")
    }

    func testBrightnessScalingAndClamping() {
        assertColor(LightSettings(brightness: 1.0).ringColor, "#FFFFFF")
        assertColor(LightSettings(brightness: 0.5).ringColor, "#808080")
        // below the floor clamps to 0.10 -> 25.5 -> 26 = 1A
        assertColor(LightSettings(brightness: 0).ringColor, "#1A1A1A")
        assertColor(LightSettings(brightness: 5).ringColor, "#FFFFFF")
        assertColor(LightSettings(brightness: 0.5, swatchId: "warm").ringColor, "#805A36")
    }

    func testClamped() {
        let c = LightSettings(isOn: true, brightness: -1, warmth: 5, ringInset: 0.9, swatchId: "mint").clamped()
        XCTAssertTrue(c.isOn)
        XCTAssertEqual(c.brightness, 0.10)
        XCTAssertEqual(c.warmth, 1.0)
        XCTAssertEqual(c.ringInset, 0.30)
        XCTAssertEqual(c.swatchId, "mint")
        let lo = LightSettings(brightness: 9, warmth: -9, ringInset: 0).clamped()
        XCTAssertEqual(lo.brightness, 1.0)
        XCTAssertEqual(lo.warmth, -1.0)
        XCTAssertEqual(lo.ringInset, 0.04)
        XCTAssertEqual(LightSettings.default.clamped(), LightSettings.default)
    }

    func testCodableRoundTrip() throws {
        let s = LightSettings(isOn: true, brightness: 0.7, warmth: -0.3, ringInset: 0.2, swatchId: "mint")
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(LightSettings.self, from: data), s)
        let d = try JSONEncoder().encode(LightSettings.default)
        XCTAssertEqual(try JSONDecoder().decode(LightSettings.self, from: d), LightSettings.default)
    }

    func testPreviewFrameKeeps916OnPhoneScreen() {
        for inset in [0.04, 0.12, 0.30] {
            let t = 402 * inset
            let f = LightGeometry.previewFrame(screenWidth: 402, screenHeight: 874, inset: inset)
            XCTAssertEqual(f.width, 402 - 2 * t, accuracy: 1e-9)
            XCTAssertEqual(f.height, f.width * 16 / 9, accuracy: 1e-9)
            XCTAssertEqual(f.x, t, accuracy: 1e-9)
            XCTAssertEqual(f.y, (874 - f.height) / 2, accuracy: 1e-9)
            XCTAssertLessThanOrEqual(f.height, 874 - 2 * t + 1e-9)
        }
        let f = LightGeometry.previewFrame(screenWidth: 402, screenHeight: 874, inset: 0.12)
        XCTAssertEqual(f.height, 543.147, accuracy: 0.001)
    }

    func testPreviewFrameHeightLimited() {
        // short wide screen: height limits, width follows 9:16, centered horizontally
        let f = LightGeometry.previewFrame(screenWidth: 800, screenHeight: 400, inset: 0.1)
        XCTAssertEqual(f.height, 240, accuracy: 1e-9)
        XCTAssertEqual(f.width, 135, accuracy: 1e-9)
        XCTAssertEqual(f.x, (800 - 135) / 2, accuracy: 1e-9)
        XCTAssertEqual(f.y, 80, accuracy: 1e-9)
    }

    func testPreviewFrameFloorsAtZero() {
        for (w, h) in [(0.0, 0.0), (-100.0, -100.0), (100.0, 10.0), (400.0, -50.0)] {
            let f = LightGeometry.previewFrame(screenWidth: w, screenHeight: h, inset: 0.3)
            XCTAssertGreaterThanOrEqual(f.width, 0)
            XCTAssertGreaterThanOrEqual(f.height, 0)
        }
        let z = LightGeometry.previewFrame(screenWidth: 0, screenHeight: 0, inset: 0.12)
        XCTAssertEqual(z.width, 0)
        XCTAssertEqual(z.height, 0)
    }

    func testGeometry() {
        XCTAssertEqual(LightGeometry.ringThickness(screenWidth: 400, inset: 0.12), 48, accuracy: 1e-9)
        XCTAssertEqual(LightGeometry.ringThickness(screenWidth: 400, inset: 0.5), 120, accuracy: 1e-9)
        XCTAssertEqual(LightGeometry.ringThickness(screenWidth: 400, inset: 0), 16, accuracy: 1e-9)
        // 400x800 at 0.1: t = 40, width 320, height 568.89 (9:16), centered
        let f = LightGeometry.previewFrame(screenWidth: 400, screenHeight: 800, inset: 0.1)
        XCTAssertEqual(f.x, 40, accuracy: 1e-9)
        XCTAssertEqual(f.width, 320, accuracy: 1e-9)
        XCTAssertEqual(f.height, 320 * 16 / 9, accuracy: 1e-9)
        XCTAssertEqual(f.y, (800 - 320 * 16 / 9) / 2, accuracy: 1e-9)
        XCTAssertEqual(LightGeometry.cornerRadius(screenWidth: 400, inset: 0.04), 16, accuracy: 1e-9)
        XCTAssertEqual(LightGeometry.cornerRadius(screenWidth: 100, inset: 0.04), 12, accuracy: 1e-9)
        XCTAssertEqual(LightGeometry.cornerRadius(screenWidth: 400, inset: 0.3), 40, accuracy: 1e-9)
        XCTAssertEqual(LightGeometry.cornerRadius(screenWidth: 400, inset: 0.12), 40, accuracy: 1e-9)
        XCTAssertEqual(LightGeometry.screenBrightnessWhileOn, 1.0)
    }
}

final class SegmentBarLayoutTests: XCTestCase {
    func testScaleSteps() {
        let cases: [(Int, Int)] = [(0, 60_000), (59_999, 60_000), (60_000, 60_000), (60_001, 180_000),
                                   (180_000, 180_000), (180_001, 300_000), (300_000, 300_000),
                                   (300_001, 600_000), (600_000, 600_000), (600_001, 1_200_000),
                                   (1_200_000, 1_200_000), (1_200_001, 1_800_000)]
        for (total, scale) in cases {
            XCTAssertEqual(SegmentBarLayout.scaleMs(totalMs: total), scale, "total \(total)")
        }
    }

    func testPiecesEmpty() {
        XCTAssertEqual(SegmentBarLayout.pieces(segmentDurationsMs: [], liveMs: nil), [])
        let live = SegmentBarLayout.pieces(segmentDurationsMs: [], liveMs: 15_000)
        XCTAssertEqual(live, [BarPiece(start: 0, width: 0.25, isLive: true)])
    }

    func testPiecesFractions() {
        let p = SegmentBarLayout.pieces(segmentDurationsMs: [15_000, 30_000], liveMs: nil)
        XCTAssertEqual(p.count, 2)
        XCTAssertEqual(p[0], BarPiece(start: 0, width: 0.25, isLive: false))
        XCTAssertEqual(p[1], BarPiece(start: 0.25, width: 0.5, isLive: false))
    }

    func testPiecesWithLiveGrowScale() {
        // 30s + 40s live = 70s -> scale 180_000
        let p = SegmentBarLayout.pieces(segmentDurationsMs: [30_000], liveMs: 40_000)
        XCTAssertEqual(p.count, 2)
        XCTAssertEqual(p[0].start, 0, accuracy: 1e-12)
        XCTAssertEqual(p[0].width, 30_000.0 / 180_000, accuracy: 1e-12)
        XCTAssertFalse(p[0].isLive)
        XCTAssertEqual(p[1].start, 30_000.0 / 180_000, accuracy: 1e-12)
        XCTAssertEqual(p[1].width, 40_000.0 / 180_000, accuracy: 1e-12)
        XCTAssertTrue(p[1].isLive)
    }

    func testPiecesNeverExceedOne() {
        let p = SegmentBarLayout.pieces(segmentDurationsMs: [700_000, 600_000], liveMs: 1)
        let end = (p.last!.start + p.last!.width)
        XCTAssertLessThanOrEqual(end, 1.0 + 1e-12)
    }
}

final class CaptureMathTests: XCTestCase {
    func testZoomClampAndPinch() {
        XCTAssertEqual(ZoomMath.clamp(0.5, min: 1, max: 10), 1)
        XCTAssertEqual(ZoomMath.clamp(20, min: 1, max: 10), 10)
        XCTAssertEqual(ZoomMath.clamp(3, min: 1, max: 10), 3)
        XCTAssertEqual(ZoomMath.pinched(base: 2, scale: 2, min: 1, max: 10), 4)
        XCTAssertEqual(ZoomMath.pinched(base: 2, scale: 100, min: 1, max: 10), 10)
        XCTAssertEqual(ZoomMath.pinched(base: 2, scale: 0.1, min: 1, max: 10), 1)
    }

    func testZoomLabel() {
        XCTAssertEqual(ZoomMath.label(1), "1x")
        XCTAssertEqual(ZoomMath.label(1.5), "1.5x")
        XCTAssertEqual(ZoomMath.label(2.04), "2x")
        XCTAssertEqual(ZoomMath.label(10), "10x")
        XCTAssertEqual(ZoomMath.label(2.06), "2.1x")
        XCTAssertEqual(ZoomMath.label(0.5), "0.5x")
    }

    func testNextPreset() {
        XCTAssertEqual(ZoomMath.presets, [1, 2])
        XCTAssertEqual(ZoomMath.nextPreset(after: 1), 2)
        XCTAssertEqual(ZoomMath.nextPreset(after: 2), 1)
        XCTAssertEqual(ZoomMath.nextPreset(after: 1.5), 2)
        XCTAssertEqual(ZoomMath.nextPreset(after: 5), 1)
        XCTAssertEqual(ZoomMath.nextPreset(after: 0.5), 1)
    }

    func testExposure() {
        XCTAssertEqual(ExposureMath.uiRange, -2...2)
        XCTAssertEqual(ExposureMath.clampBias(5, min: -1.5, max: 1.5), 1.5)
        XCTAssertEqual(ExposureMath.clampBias(-5, min: -1.5, max: 1.5), -1.5)
        XCTAssertEqual(ExposureMath.clampBias(0.3, min: -1.5, max: 1.5), 0.3)
    }

    func testAudioMeter() {
        XCTAssertEqual(AudioMeter.level(fromDecibels: -160), 0)
        XCTAssertEqual(AudioMeter.level(fromDecibels: -60), 0)
        XCTAssertEqual(AudioMeter.level(fromDecibels: -30), 0.5, accuracy: 1e-12)
        XCTAssertEqual(AudioMeter.level(fromDecibels: 0), 1)
        XCTAssertEqual(AudioMeter.level(fromDecibels: 10), 1)
        // attack is instant, release is slow
        XCTAssertEqual(AudioMeter.smoothed(previous: 0.2, next: 0.9), 0.9)
        XCTAssertEqual(AudioMeter.smoothed(previous: 0.5, next: 0.5), 0.5)
        XCTAssertEqual(AudioMeter.smoothed(previous: 0.5, next: 0.1), 0.42, accuracy: 1e-12)
        XCTAssertEqual(AudioMeter.smoothed(previous: 0.5, next: 0.48), 0.48, accuracy: 1e-12)
        XCTAssertEqual(AudioMeter.smoothed(previous: 0.5, next: 0.1, releasePerTick: 0.2), 0.3, accuracy: 1e-12)
    }

    func testMirrorPolicy() {
        XCTAssertTrue(MirrorPolicy.previewMirrored(camera: .front, userWantsMirror: true))
        XCTAssertFalse(MirrorPolicy.previewMirrored(camera: .front, userWantsMirror: false))
        XCTAssertFalse(MirrorPolicy.previewMirrored(camera: .back, userWantsMirror: true))
        XCTAssertFalse(MirrorPolicy.recordedFileMirrored)
    }
}

final class FormattingTests: XCTestCase {
    func testDuration() {
        XCTAssertEqual(Formatting.duration(ms: 0), "0:00")
        XCTAssertEqual(Formatting.duration(ms: 7_900), "0:07")
        XCTAssertEqual(Formatting.duration(ms: 59_999), "0:59")
        XCTAssertEqual(Formatting.duration(ms: 60_000), "1:00")
        XCTAssertEqual(Formatting.duration(ms: 65_000), "1:05")
        XCTAssertEqual(Formatting.duration(ms: 3_599_999), "59:59")
        XCTAssertEqual(Formatting.duration(ms: 3_600_000), "1:00:00")
        XCTAssertEqual(Formatting.duration(ms: 3_723_000), "1:02:03")
        XCTAssertEqual(Formatting.duration(ms: -500), "0:00")
    }

    func testBytes() {
        XCTAssertEqual(Formatting.bytes(0), "0 B")
        XCTAssertEqual(Formatting.bytes(-1), "0 B")
        XCTAssertEqual(Formatting.bytes(999), "999 B")
        XCTAssertEqual(Formatting.bytes(1_000), "1.0 KB")
        XCTAssertEqual(Formatting.bytes(1_500), "1.5 KB")
        XCTAssertEqual(Formatting.bytes(2_000_000), "2.0 MB")
        XCTAssertEqual(Formatting.bytes(1_234_000_000), "1.23 GB")
        XCTAssertEqual(Formatting.bytes(1_000_000_000), "1.00 GB")
        XCTAssertEqual(Formatting.bytes(1_005_000_000), "1.01 GB")
        XCTAssertEqual(Formatting.bytes(1_001_000_000), "1.00 GB")
        // rounding that would print 1000.0 promotes to the next unit
        XCTAssertEqual(Formatting.bytes(999_950), "1.0 MB")
        XCTAssertEqual(Formatting.bytes(999_949), "999.9 KB")
        XCTAssertEqual(Formatting.bytes(1_500_000_000_000), "1.50 TB")
        XCTAssertFalse(Formatting.bytes(Int64.max).isEmpty)
    }
}

final class DraftReconcilerTests: XCTestCase {
    func row(_ order: Int, _ name: String) -> SegmentInfo {
        SegmentInfo(order: order, fileName: name, durationMs: 1000, camera: .front)
    }

    func testAllPresent() {
        let rows = [row(0, "seg_1.mov"), row(1, "seg_2.mov")]
        let r = DraftReconciler.reconcile(rows: rows, segmentFilesOnDisk: ["seg_2.mov", "seg_1.mov"])
        XCTAssertEqual(r.keep, rows)
        XCTAssertEqual(r.missingFileRowIds, [])
        XCTAssertEqual(r.orphanFileNames, [])
    }

    func testMissingFilesAndRenumbering() {
        let a = row(0, "seg_1.mov"), b = row(1, "seg_2.mov"), c = row(2, "seg_3.mov")
        let r = DraftReconciler.reconcile(rows: [a, b, c], segmentFilesOnDisk: ["seg_1.mov", "seg_3.mov"])
        XCTAssertEqual(r.keep.map(\.fileName), ["seg_1.mov", "seg_3.mov"])
        XCTAssertEqual(r.keep.map(\.order), [0, 1])
        XCTAssertEqual(r.missingFileRowIds, [b.id])
        XCTAssertEqual(r.orphanFileNames, [])
    }

    func testOrphansSortedByIndexNumerically() {
        let r = DraftReconciler.reconcile(rows: [row(0, "seg_1.mov")],
                                          segmentFilesOnDisk: ["seg_10.mov", "seg_1.mov", "seg_2.mov", "seg_9.mp4"])
        XCTAssertEqual(r.orphanFileNames, ["seg_2.mov", "seg_9.mp4", "seg_10.mov"])
    }

    func testNonSegmentFilesIgnored() {
        let r = DraftReconciler.reconcile(rows: [],
                                          segmentFilesOnDisk: ["export.mp4", "thumb.jpg", "seg_0.mov", "SEG_1.MOV", "seg_4.mov"])
        XCTAssertEqual(r.orphanFileNames, ["seg_4.mov"])
        XCTAssertEqual(r.keep, [])
    }

    func testRowReferencingInvalidNameCountsAsMissing() {
        let bad = row(0, "weird.mov")
        let r = DraftReconciler.reconcile(rows: [bad], segmentFilesOnDisk: ["weird.mov"])
        XCTAssertEqual(r.missingFileRowIds, [bad.id])
        XCTAssertEqual(r.keep, [])
    }

    func testSortsRowsByOrderAndRenumbers() {
        let a = row(7, "seg_5.mov"), b = row(3, "seg_2.mov")
        let r = DraftReconciler.reconcile(rows: [a, b], segmentFilesOnDisk: ["seg_5.mov", "seg_2.mov"])
        XCTAssertEqual(r.keep.map(\.fileName), ["seg_2.mov", "seg_5.mov"])
        XCTAssertEqual(r.keep.map(\.order), [0, 1])
    }

    func testDuplicateDiskNamesDeduped() {
        let r = DraftReconciler.reconcile(rows: [], segmentFilesOnDisk: ["seg_1.mov", "seg_1.mov"])
        XCTAssertEqual(r.orphanFileNames, ["seg_1.mov"])
    }

    func testEmpty() {
        let r = DraftReconciler.reconcile(rows: [], segmentFilesOnDisk: [])
        XCTAssertEqual(r, DraftReconciliation(keep: [], missingFileRowIds: [], orphanFileNames: []))
    }
}

final class ExportSpaceAndTitleTests: XCTestCase {
    func testShortExportsNeedTheFloor() {
        XCTAssertEqual(ExportSpacePolicy.requiredBytes(totalMs: 10_000), 500_000_000)
        XCTAssertEqual(ExportSpacePolicy.requiredBytes(totalMs: 0), 500_000_000)
    }

    func testLongExportsScaleWithLength() {
        // 600 s * 1.5 MB * 2 = 1.8 GB
        XCTAssertEqual(ExportSpacePolicy.requiredBytes(totalMs: 600_000), 1_800_000_000)
    }

    func testRoomCheckAtTheBoundary() {
        XCTAssertTrue(ExportSpacePolicy.hasRoom(freeBytes: 500_000_000, totalMs: 1000))
        XCTAssertFalse(ExportSpacePolicy.hasRoom(freeBytes: 499_999_999, totalMs: 1000))
        XCTAssertFalse(ExportSpacePolicy.hasRoom(freeBytes: 1_799_999_999, totalMs: 600_000))
        XCTAssertTrue(ExportSpacePolicy.hasRoom(freeBytes: 1_800_000_000, totalMs: 600_000))
    }

    func testTitlesAreTrimmedCappedAndNeverEmpty() {
        XCTAssertEqual(ProjectTitle.normalized("  Hi  "), "Hi")
        XCTAssertNil(ProjectTitle.normalized("   \n"))
        XCTAssertEqual(ProjectTitle.normalized(String(repeating: "a", count: 150))?.count, 100)
    }
}
