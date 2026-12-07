import Foundation
import BurnCore
import BurnProcessing
import BurnMedia
import BurnOllama

struct AnalysisSnapshot: Sendable {
    var result: ProcessingResult
    var before: BurnMetrics
    var after: BurnMetrics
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
    func render(_ source: PixelImage, snapshot: AnalysisSnapshot, mode: InspectionMode, inspectCleaned: Bool,
                reference: SIMD3<Float>, gain: Float, period: Float, options: CleanupOptions, overlay: PixelImage?) throws -> PixelImage {
        try Task.checkCancellation()
        let input = inspectCleaned ? snapshot.result.cleaned : source
        switch mode {
        case .original: return source
        case .levels: return analyzer.levels(input, reference: reference, gain: gain)
        case .sine: return analyzer.sine(input, period: period)
        case .cleaned: return snapshot.result.cleaned
        case .mask: return overlay ?? source
        case .natural, .residual:
            let result = inspectCleaned ? try processor.process(input, options: options, buildMaps: true) : snapshot.result
            return (mode == .natural ? result.natural : result.residual) ?? source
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
    let masks: any MaskCompositing
    let coordinator: ProcessingCoordinator
    init(processor: any ImageProcessing = ProcessorFactory.makeDefault(), analyzer: any InspectionAnalyzing = InspectionAnalyzer(),
         images: any ImageFileServicing = ImageFileService(), videos: any VideoFileServicing = VideoFileService(),
         evidence: any EvidenceExporting = EvidenceExporter(), masks: any MaskCompositing = MaskCompositor()) {
        self.processor = processor; self.analyzer = analyzer; self.images = images; self.videos = videos; self.evidence = evidence; self.masks = masks
        coordinator = ProcessingCoordinator(processor: processor, analyzer: analyzer)
    }
}

enum InspectionMode: String, CaseIterable, Identifiable {
    case original = "Original", levels = "RGB levels", natural = "Color boost", residual = "Residual map", sine = "Sine bands", cleaned = "Cleaned", mask = "AI mask"
    var id: String { rawValue }
}
