import Foundation
import CoreGraphics
import CoreText
import BurnCore

public protocol EvidenceExporting: Sendable {
    func panel(original: PixelImage, cleaned: PixelImage, spots: [InspectionSpot], title: String) throws -> PixelImage
}

public final class EvidenceExporter: EvidenceExporting {
    private let analyzer: any InspectionAnalyzing
    public init(analyzer: any InspectionAnalyzing = InspectionAnalyzer()) { self.analyzer = analyzer }
    public func panel(original: PixelImage, cleaned: PixelImage, spots: [InspectionSpot], title: String) throws -> PixelImage {
        guard original.width == cleaned.width, original.height == cleaned.height, !spots.isEmpty, spots.count <= 4 else { throw BurnError.message("Evidence requires matching images and one to four spots.") }
        let tw = min(340, original.width), th = min(210, original.height), pad = 16, header = 32, banner = 64
        let w = tw * 4 + pad * 5, h = banner + (th + header + pad) * spots.count + pad
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw BurnError.message("Cannot allocate evidence panel.") }
        context.setFillColor(CGColor(red: 0.065, green: 0.08, blue: 0.11, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        func text(_ value: String, x: Int, top: Int, size: CGFloat) {
            let attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, size, nil), NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.92, alpha: 1)]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
            context.textPosition = CGPoint(x: x, y: h - top); CTLineDraw(line, context)
        }
        text("Burn Inspector · \(title)", x: pad, top: 23, size: 15)
        let before = analyzer.metrics(original), after = analyzer.metrics(cleaned)
        text(String(format: "Stripe index %.3f → %.3f · Fixed RGB reference per row · Zero spatial filtering in levels views", before.stripeScore, after.stripeScore), x: pad, top: 45, size: 11)
        for (row, spot) in spots.enumerated() {
            let x = max(0, min(original.width - tw, spot.x - tw / 2)), y = max(0, min(original.height - th, spot.y - th / 2))
            let a = try original.cropped(x: x, y: y, width: tw, height: th), b = try cleaned.cropped(x: x, y: y, width: tw, height: th)
            let panels = [a, analyzer.levels(a, reference: spot.reference, gain: spot.gain), b, analyzer.levels(b, reference: spot.reference, gain: spot.gain)]
            let labels = ["\(spot.name) · Original 1:1", "Original levels ×\(Int(spot.gain))", "Cleaned 1:1", "Cleaned levels ×\(Int(spot.gain))"]
            let top = banner + row * (th + header + pad)
            for col in 0..<4 {
                let xx = pad + col * (tw + pad)
                text(labels[col], x: xx, top: top + 20, size: 11)
                context.draw(try panels[col].cgImage(), in: CGRect(x: xx, y: h - top - header - th, width: tw, height: th))
            }
        }
        guard let result = context.makeImage() else { throw BurnError.message("Evidence rendering failed.") }
        return try PixelImage(cgImage: result)
    }
}
