# Class and protocol reference

## BurnCore

| Type | Role |
| --- | --- |
| `PixelImage` | Validated width/height and straight-alpha, top-left, 8-bit sRGB RGBA pixels; safe crop operation |
| `CleanupOptions` | Radius, sampling stride, sigma values, boosts, passes, dither and background settings; validates bounds |
| `ProcessingResult` | Cleaned image and optional first-pass diagnostic maps |
| `BurnMetrics` | Chroma deviation, horizontal stripe score, and number of usable tiles |
| `InspectionSpot` | Named evidence ROI center, fixed sampled RGB and gain |
| `ImageProcessing` | Engine name plus cancellable `process(_:options:buildMaps:)` boundary |
| `InspectionAnalyzing` / `InspectionAnalyzer` | Patch median, zero-filter levels, sine bands, metrics |
| `ColorMath` | Shared YCbCr conversion and clamped byte quantization |
| `BurnError` | User-facing localized errors |

## BurnProcessing

| Class | Role |
| --- | --- |
| `MetalImageProcessor` | Compiles the bundled kernel, submits GPU passes and retrieves output buffers |
| `CPUImageProcessor` | Independent Swift reference with the same equations and deterministic dither |
| `BackgroundFlattener` | Flood-fills only border-connected colors and feathers one pixel near subject edges |
| `ProcessorFactory` | Selects Metal, or a visibly named CPU fallback when GPU initialization fails |

## BurnMedia

| Protocol / implementation | Role |
| --- | --- |
| `ImageFileServicing` / `ImageFileService` | ImageIO orientation-aware import, sRGB conversion, PNG encode and atomic save |
| `PixelImage` CoreGraphics extension | Straight-alpha/CGImage bridge and display images |
| `EvidenceExporting` / `EvidenceExporter` | CoreGraphics/CoreText four-column comparison report with fixed references |
| `VideoFileServicing` / `VideoFileService` | Metadata/index read, exact presentation-time seeks, streaming GPU cleanup and MP4 export |
| `VideoSource` | URL/asset, sorted presentation timestamps, duration, dimensions and nominal FPS |

## BurnPlayback

| Type | Role |
| --- | --- |
| `NativeVideoPlayer` | `NSViewRepresentable` owning an `AVPlayerView` surface, explicit player binding, aspect-fit rendering, and teardown |

## GUI and CLI

| Type | Role |
| --- | --- |
| `BurnInspectorApp` | Window scene and Open/Paste commands |
| `ApplicationLifecycle` | Finder launch/reopen and window activation |
| `AppServices` | Injectable service composition root |
| `InspectorViewModel` | Main-actor document lifecycle, settings, preview/render tasks, video transport and user actions |
| `ProcessingCoordinator` | Actor boundary for preview GPU work and diagnostic rendering |
| `AnalysisSnapshot` | Processing result with before/after metrics |
| `InspectionMode` | Explicit set of diagnostic/output modes |
| `InspectorView` | Main layout, toolbar, status, drag/drop and errors |
| `ImageCanvas` | Fit/pixel zoom, sample coordinates, original/current comparison |
| `VideoTransport` | Timestamp-indexed scrubber, frame steps and playback control |
| `InspectorSidebar` | Inspection controls, cleanup parameters, metrics and export |
| `BurnInspectorCLI` | Image, frame, video and demo commands for scripts and headless checks |

The UI does not contain pixel-filter equations, container writing or shader code. A different front end can reuse the same library targets.
