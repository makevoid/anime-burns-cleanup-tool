import XCTest
import BurnCore
import BurnOllama

final class GroundingTests: XCTestCase {
    func testCOCORLEColumnOrderAndMalformedInputs() throws {
        // 3 columns × 2 rows, column-major runs 1 background, 3 foreground, 2 background.
        let mask = try GroundingDecoder().decodeRLE(counts: "132", width: 3, height: 2)
        XCTAssertEqual(mask.pixels, [0, 255, 0, 255, 255, 0])
        for bad in ["", "1", "9", "P", "!"] { XCTAssertThrowsError(try GroundingDecoder().decodeRLE(counts: bad, width: 3, height: 2)) }
        let json = #"{"multi_modal":[{"type":"segmentation","masks":[{"size":[2,3],"counts":"132"}]},{"type":"points","coordinates":[{"x":1.5,"y":0.5}]}]}"#
        let parsed = try GroundingDecoder().decode(Data(json.utf8))
        XCTAssertEqual(parsed.masks.first?.pixels, mask.pixels); XCTAssertEqual(parsed.points.first?.x, 1.5)
    }
    func testProtectionHalosAndInvalidMaskSize() throws {
        func solid(_ rgb: [UInt8]) throws -> PixelImage { try PixelImage(width: 80, height: 80, rgba: Array(repeating: rgb + [255], count: 80 * 80).flatMap { $0 }) }
        let original = try solid([220, 210, 205]), gentle = try solid([220, 200, 200]), strong = try solid([180, 180, 180])
        let mask = SegmentationMask(width: 80, height: 80, pixels: Array(repeating: 255, count: 6400))
        let result = try MaskCompositor().composite(original: original, gentle: gentle, strong: strong, grounding: Grounding(masks: [mask], protectPoints: [GroundingPoint(x: 20, y: 20)]), protectRadius: 16, includeBackground: false)
        XCTAssertEqual(result.cleaned.rgb(at: 20 * 80 + 20), gentle.rgb(at: 20 * 80 + 20))
        XCTAssertEqual(result.cleaned.rgb(at: 65 * 80 + 65), strong.rgb(at: 65 * 80 + 65))
        XCTAssertThrowsError(try MaskCompositor().composite(original: original, gentle: gentle, strong: strong, grounding: Grounding(masks: [SegmentationMask(width: 1, height: 1, pixels: [255])]), protectRadius: 16, includeBackground: false))
    }
    func testOllamaRejectsRemoteEndpoints() throws {
        XCTAssertThrowsError(try OllamaClient(baseURL: URL(string: "https://example.com")!))
        XCTAssertThrowsError(try OllamaClient(baseURL: URL(string: "http://localhost@evil.example")!))
        XCTAssertNoThrow(try OllamaClient())
    }
}
