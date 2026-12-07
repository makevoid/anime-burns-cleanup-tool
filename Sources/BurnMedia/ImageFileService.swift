import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import BurnCore

public protocol ImageFileServicing: Sendable {
    func read(_ url: URL) throws -> PixelImage
    func pngData(_ image: PixelImage) throws -> Data
    func writePNG(_ image: PixelImage, to url: URL) throws
}

public final class ImageFileService: ImageFileServicing {
    public init() {}
    public func read(_ url: URL) throws -> PixelImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 32768, height <= 32768, width * height <= 80_000_000 else {
            throw BurnError.message("Cannot decode this image, or it exceeds 80 megapixels.")
        }
        // ImageIO applies EXIF orientation before the top-left RGBA conversion.
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                      kCGImageSourceCreateThumbnailWithTransform: true,
                                      kCGImageSourceThumbnailMaxPixelSize: max(width, height)]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw BurnError.message("Cannot decode image pixels.") }
        return try PixelImage(cgImage: cg)
    }
    public func pngData(_ image: PixelImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { throw BurnError.message("Cannot create PNG encoder.") }
        CGImageDestinationAddImage(destination, try image.cgImage(), nil)
        guard CGImageDestinationFinalize(destination) else { throw BurnError.message("PNG encoding failed.") }
        return data as Data
    }
    public func writePNG(_ image: PixelImage, to url: URL) throws { try pngData(image).write(to: url, options: .atomic) }
}

public extension PixelImage {
    init(cgImage: CGImage) throws {
        let w = cgImage.width, h = cgImage.height
        guard w > 0, h > 0, w <= 32768, h <= 32768, w * h <= 80_000_000 else { throw BurnError.message("Image exceeds the 80 megapixel limit.") }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let color = CGColorSpace(name: CGColorSpace.sRGB)!
        let success = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: color,
                                          bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard success else { throw BurnError.message("Cannot allocate image context.") }
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let a = Int(bytes[i + 3])
            if a > 0 && a < 255 { for ch in 0..<3 { bytes[i + ch] = UInt8(min(255, (Int(bytes[i + ch]) * 255 + a / 2) / a)) } }
        }
        try self.init(width: w, height: h, rgba: bytes)
    }
    func cgImage() throws -> CGImage {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw BurnError.message("Cannot create display image.")
        }
        return image
    }
}
