import Foundation
import BurnCore

public struct GroundingPoint: Codable, Sendable {
    public let x: Double
    public let y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}
public struct SegmentationMask: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]
    public init(width: Int, height: Int, pixels: [UInt8]) { self.width = width; self.height = height; self.pixels = pixels }
}
public struct Grounding: Sendable {
    public var masks: [SegmentationMask] = []
    public var protectPoints: [GroundingPoint] = []
    public var boostPoints: [GroundingPoint] = []
    public init(masks: [SegmentationMask] = [], protectPoints: [GroundingPoint] = [], boostPoints: [GroundingPoint] = []) {
        self.masks = masks; self.protectPoints = protectPoints; self.boostPoints = boostPoints
    }
}

public final class GroundingDecoder: Sendable {
    private struct Document: Decodable {
        struct Element: Decodable {
            struct RLE: Decodable { let size: [Int]; let counts: String }
            let type: String
            let coordinates: [GroundingPoint]?
            let masks: [RLE]?
        }
        let multi_modal: [Element]?
    }
    public init() {}
    public func decode(_ data: Data) throws -> (masks: [SegmentationMask], points: [GroundingPoint]) {
        let document = try JSONDecoder().decode(Document.self, from: data)
        var masks = [SegmentationMask](), points = [GroundingPoint]()
        for element in document.multi_modal ?? [] {
            if element.type == "points" { points += (element.coordinates ?? []).filter { $0.x.isFinite && $0.y.isFinite } }
            if element.type == "segmentation" {
                for mask in element.masks ?? [] {
                    guard mask.size.count == 2 else { throw BurnError.message("Invalid mask dimensions.") }
                    masks.append(try decodeRLE(counts: mask.counts, width: mask.size[1], height: mask.size[0]))
                }
            }
        }
        return (masks, points)
    }
    public func decodeRLE(counts: String, width: Int, height: Int) throws -> SegmentationMask {
        guard width > 0, height > 0, width <= 32768, height <= 32768, width * height <= 80_000_000 else { throw BurnError.message("Invalid mask size.") }
        let bytes = Array(counts.utf8), total = width * height
        var runs = [Int](), p = 0, sum = 0
        while p < bytes.count {
            var value = 0, shift = 0, more = true
            while more {
                guard p < bytes.count, (48...111).contains(bytes[p]), shift <= 30 else { throw BurnError.message("Malformed or truncated COCO RLE mask.") }
                let c = Int(bytes[p]) - 48; p += 1
                value |= (c & 31) << shift; shift += 5; more = c & 32 != 0
                if !more && c & 16 != 0 { value |= -1 << shift }
            }
            if runs.count > 2 { value += runs[runs.count - 2] }
            guard value >= 0, value <= total - sum else { throw BurnError.message("COCO RLE exceeds image bounds.") }
            runs.append(value); sum += value
            guard runs.count <= total * 2 + 1 else { throw BurnError.message("Too many mask runs.") }
        }
        guard sum == total else { throw BurnError.message("COCO RLE does not cover the image.") }
        var pixels = [UInt8](repeating: 0, count: total), pos = 0
        for (index, run) in runs.enumerated() {
            if index % 2 == 1 { for i in pos..<(pos + run) { pixels[(i % height) * width + i / height] = 255 } }
            pos += run
        }
        return SegmentationMask(width: width, height: height, pixels: pixels)
    }
}
