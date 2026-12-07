import Foundation
import BurnCore
import BurnProcessing
import BurnMedia

struct AnalysisSnapshot: Sendable {
    var result: ProcessingResult
    var before: BurnMetrics
    var after: BurnMetrics
}

struct PreviewImages: Sendable {
    var original: PixelImage
    var cleaned: PixelImage
}

/// Serializes preview processing off the main actor; services are injected at the boundary.
actor ProcessingCoordinator {
    let processor: any ImageProcessing
    let analyzer: any InspectionAnalyzing
    init(processor: any ImageProcessing, analyzer: any InspectionAnalyzing) { self.processor = processor; self.analyzer = analyzer }
    func analyze(_ source: PixelImage, options: CleanupOptions) throws -> AnalysisSnapshot {
        try Task.checkCancellation()
        let result = try processor.process(source, options: options, buildMaps: true)
        return AnalysisSnapshot(result: result, before: analyzer.metrics(source), after: analyzer.metrics(result.cleaned))
    }
    func render(_ source: PixelImage, snapshot: AnalysisSnapshot, mode: InspectionMode,
                reference: SIMD3<Float>, gain: Float, period: Float, options: CleanupOptions) throws -> PreviewImages {
        try Task.checkCancellation()
        let cleaned = snapshot.result.cleaned
        switch mode {
        case .original: return PreviewImages(original: source, cleaned: source)
        case .levels:
            return PreviewImages(original: analyzer.levels(source, reference: reference, gain: gain),
                                 cleaned: analyzer.levels(cleaned, reference: reference, gain: gain))
        case .sine:
            return PreviewImages(original: analyzer.sine(source, period: period), cleaned: analyzer.sine(cleaned, period: period))
        case .cleaned: return PreviewImages(original: source, cleaned: cleaned)
        case .natural, .residual:
            let result = try processor.process(cleaned, options: options, buildMaps: true)
            return PreviewImages(original: (mode == .natural ? snapshot.result.natural : snapshot.result.residual) ?? source,
                                 cleaned: (mode == .natural ? result.natural : result.residual) ?? cleaned)
        }
    }
}

/// Composition root: UI depends on protocols, concrete implementations are selected once.
struct AppServices {
    let processor: any ImageProcessing
    let analyzer: any InspectionAnalyzing
    let images: any ImageFileServicing
    let videos: any VideoFileServicing
    let evidence: any EvidenceExporting
    let coordinator: ProcessingCoordinator
    init(processor: any ImageProcessing = ProcessorFactory.makeDefault(), analyzer: any InspectionAnalyzing = InspectionAnalyzer(),
         images: any ImageFileServicing = ImageFileService(), videos: any VideoFileServicing = VideoFileService(),
         evidence: any EvidenceExporting = EvidenceExporter()) {
        self.processor = processor; self.analyzer = analyzer; self.images = images; self.videos = videos; self.evidence = evidence
        coordinator = ProcessingCoordinator(processor: processor, analyzer: analyzer)
    }
}

enum InspectionMode: String, CaseIterable, Identifiable {
    case original = "Original", levels = "RGB levels", natural = "Color boost", residual = "Residual map", sine = "Sine bands", cleaned = "Cleaned"
    var id: String { rawValue }
}
