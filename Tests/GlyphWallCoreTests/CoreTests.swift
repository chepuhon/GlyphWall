import Foundation
import GlyphWallCore
import XCTest

final class CoreTests: XCTestCase {
    private func data(_ frame: String = "....\n ###\n -- \n    ", id: String = "static-shadow", palette: [String] = ["#000000", "#123456", "#557799", "#FFFFFF"]) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "id": id, "title": "Сцена", "subtitle": "Описание", "palette": palette,
            "cols": 4, "rows": 4, "fps": 10, "frames": [frame, frame]
        ])
    }

    func testSceneUsesStrictASCIIRectangle() throws {
        let v = try Scene.read(data())
        XCTAssertEqual(v.id, "static-shadow")
        XCTAssertEqual(v.frames.count, 2)
        XCTAssertThrowsError(try Scene.read(data("...\n ###\n -- \n    ")))
        XCTAssertThrowsError(try Scene.read(data("....\n #я#\n -- \n    ")))
        XCTAssertThrowsError(try Scene.read(data("....\r\n ###\r\n -- \r\n    ")))
    }

    func testSceneRejectsBadIdentifierAndPalette() throws {
        XCTAssertThrowsError(try Scene.read(data(id: "../music")))
        XCTAssertThrowsError(try Scene.read(data(palette: ["#12", "#123456", "#557799", "#FFFFFF"])))
        XCTAssertThrowsError(try Scene.read(data(palette: ["#nothex", "#123456", "#557799", "#FFFFFF"])))
        XCTAssertNil(Scene.rgb("123456"))
    }

    func testFrameIndexLoopsRatherThanDroppingSourceSpeed() throws {
        let v = try Scene.read(data())
        XCTAssertEqual(v.frameIndex(elapsed: 0), 0)
        XCTAssertEqual(v.frameIndex(elapsed: 0.1), 1)
        XCTAssertEqual(v.frameIndex(elapsed: 0.2), 0)
        XCTAssertEqual(v.frameIndex(elapsed: .infinity), 0)
        XCTAssertEqual(v.frameIndex(elapsed: -0.5), 0)
    }

    func testIrregularGifDelays() {
        let timeline = FrameClock(delays: [0.12, 0.28])
        XCTAssertEqual(timeline.duration, 0.4, accuracy: 1e-8)
        XCTAssertEqual(timeline.index(at: 0.119), 0)
        XCTAssertEqual(timeline.index(at: 0.12), 1)
        XCTAssertEqual(timeline.index(at: timeline.duration), 0)
        XCTAssertEqual(FrameClock(delays: []).index(at: 10), 0)
        XCTAssertEqual(FrameClock(delays: [0, .nan]).duration, 0.2, accuracy: 1e-8)
    }

    func testFitFillStretchDoNotDistortFitOrFill() {
        let image = CGSize(width: 100, height: 200)
        let bounds = CGSize(width: 200, height: 100)
        XCTAssertEqual(PixelGeometry.drawRect(image: image, in: bounds, mode: .fit),
                       CGRect(x: 75, y: 0, width: 50, height: 100))
        XCTAssertEqual(PixelGeometry.drawRect(image: image, in: bounds, mode: .fill),
                       CGRect(x: 0, y: -150, width: 200, height: 400))
        XCTAssertEqual(PixelGeometry.drawRect(image: image, in: bounds, mode: .stretch),
                       CGRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertEqual(PixelGeometry.drawRect(image: .zero, in: bounds, mode: .fit), .zero)
    }

    func testUpscaleValidatesIntegerBudgets() {
        XCTAssertEqual(PixelGeometry.upscaledSize(width: 64, height: 48, factor: 2), CGSize(width: 128, height: 96))
        XCTAssertEqual(PixelGeometry.upscaledSize(width: 480, height: 640, factor: 4), CGSize(width: 1920, height: 2560))
        XCTAssertNil(PixelGeometry.upscaledSize(width: 3000, height: 2500, factor: 4))
        XCTAssertNil(PixelGeometry.upscaledSize(width: 4096, height: 4096, factor: 2)) // pixel count, not edge
        XCTAssertNil(PixelGeometry.upscaledSize(width: Int.max, height: 1, factor: 2))
        XCTAssertNil(PixelGeometry.upscaledSize(width: 10, height: 10, factor: 100))
    }

    func testPerScreenStyleRoundsTripsAndClampsUntrustedValues() throws {
        let scene = DisplaySettings(assetID: "one", style: .init(layout: .fit, frameLimit: 120, brightness: 0, speed: 500))
        let second = DisplaySettings(assetID: "two", style: .init(layout: .fill))
        let value = try JSONDecoder().decode([String: DisplaySettings].self,
            from: JSONEncoder().encode(["1": scene, "2": second]))
        XCTAssertEqual(value["1"], scene)
        XCTAssertEqual(value["2"], second)
        XCTAssertEqual(value["1"]?.style.effectiveBrightness, 0.2)
        XCTAssertEqual(value["1"]?.style.effectiveSpeed, 2)
        XCTAssertEqual(value["1"]?.style.effectiveFPS, 60)
    }

    func testFormatRoutingDoesNotTrustAnUnknownExtension() {
        XCTAssertEqual(WallKind.tentativeKind(forExtension: "JPG"), .photo)
        XCTAssertEqual(WallKind.tentativeKind(forExtension: "GIF"), .animated)
        XCTAssertEqual(WallKind.tentativeKind(forExtension: "M4V"), .video)
        XCTAssertEqual(WallKind.tentativeKind(forExtension: "glyphwall"), .ascii)
        XCTAssertNil(WallKind.tentativeKind(forExtension: "pdf"))
    }
}
