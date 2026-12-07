import Foundation

public enum BurnError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}

/// Top-left origin, straight-alpha, 8-bit sRGB RGBA. No UI or media-framework dependencies.
public struct PixelImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public var rgba: [UInt8]
    public var count: Int { width * height }
    public init(width: Int, height: Int, rgba: [UInt8]) throws {
        guard width > 0, height > 0, width <= 32768, height <= 32768,
              width * height <= 80_000_000, rgba.count == width * height * 4 else {
            throw BurnError.message("Invalid image dimensions or RGBA buffer (maximum 80 megapixels).")
        }
        self.width = width; self.height = height; self.rgba = rgba
    }
    public func rgb(at index: Int) -> SIMD3<Float> {
        let o = index * 4
        return SIMD3(Float(rgba[o]), Float(rgba[o + 1]), Float(rgba[o + 2]))
    }
    public func cropped(x: Int, y: Int, width: Int, height: Int) throws -> PixelImage {
        guard x >= 0, y >= 0, width > 0, height > 0, x + width <= self.width, y + height <= self.height else {
            throw BurnError.message("Crop lies outside the image.")
        }
        var bytes = [UInt8](); bytes.reserveCapacity(width * height * 4)
        for row in y..<(y + height) { bytes.append(contentsOf: rgba[(row * self.width + x) * 4..<(row * self.width + x + width) * 4]) }
        return try PixelImage(width: width, height: height, rgba: bytes)
    }
}

public struct CleanupOptions: Sendable, Equatable {
    public var radius = 32
    public var stride = 4
    public var lumaSigma: Float = 5.5
    public var chromaSigma: Float = 5.5
    public var lumaBoost: Float = 14
    public var chromaBoost: Float = 24
    public var passes = 1
    public var dither = true
    public var flattenBackground = false
    public var backgroundTolerance = 16
    public init() {}
    public func validated() throws -> CleanupOptions {
        guard (1...96).contains(radius), (1...16).contains(stride), (1...3).contains(passes),
              lumaSigma.isFinite, chromaSigma.isFinite, lumaBoost.isFinite, chromaBoost.isFinite,
              lumaSigma > 0, chromaSigma > 0, (0...255).contains(backgroundTolerance) else {
            throw BurnError.message("Invalid cleanup parameters.")
        }
        return self
    }
}

public struct BurnMetrics: Sendable {
    public let chromaStandardDeviation: Double
    public let stripeScore: Double
    public let sampledTiles: Int
    public init(chromaStandardDeviation: Double, stripeScore: Double, sampledTiles: Int) {
        self.chromaStandardDeviation = chromaStandardDeviation; self.stripeScore = stripeScore; self.sampledTiles = sampledTiles
    }
}

public struct ProcessingResult: Sendable {
    public let cleaned: PixelImage
    public let natural: PixelImage?
    public let residual: PixelImage?
    public init(cleaned: PixelImage, natural: PixelImage? = nil, residual: PixelImage? = nil) {
        self.cleaned = cleaned; self.natural = natural; self.residual = residual
    }
}

public protocol ImageProcessing: Sendable {
    var name: String { get }
    func process(_ image: PixelImage, options: CleanupOptions, buildMaps: Bool) throws -> ProcessingResult
}

public struct InspectionSpot: Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var x: Int
    public var y: Int
    public var reference: SIMD3<Float>
    public var gain: Float
    public init(name: String, x: Int, y: Int, reference: SIMD3<Float>, gain: Float) {
        id = UUID(); self.name = name; self.x = x; self.y = y; self.reference = reference; self.gain = gain
    }
}

public enum ColorMath {
    public static func byte(_ value: Float) -> UInt8 { UInt8(max(0, min(255, value.rounded(.toNearestOrEven)))) }
    public static func ycc(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(0.299 * rgb.x + 0.587 * rgb.y + 0.114 * rgb.z,
              -0.168736 * rgb.x - 0.331264 * rgb.y + 0.5 * rgb.z + 128,
              0.5 * rgb.x - 0.418688 * rgb.y - 0.081312 * rgb.z + 128)
    }
    public static func rgb(_ ycc: SIMD3<Float>) -> SIMD3<Float> {
        let cb = ycc.y - 128, cr = ycc.z - 128
        return SIMD3(ycc.x + 1.402 * cr, ycc.x - 0.344136 * cb - 0.714136 * cr, ycc.x + 1.772 * cb)
    }
}
