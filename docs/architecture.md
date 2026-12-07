# Architecture

Burn Inspector is a native macOS application composed of independent Swift Package Manager targets. SwiftUI owns presentation; framework-specific I/O and processing live behind service protocols. The port does not embed the JavaScript app or start a local web server.

```mermaid
flowchart TD
    GUI[BurnInspector: SwiftUI views + ViewModel] --> Services[AppServices composition root]
    Services --> Coordinator[ProcessingCoordinator actor]
    Coordinator --> Processing[BurnProcessing]
    Services --> Media[BurnMedia]
    Services --> AI[BurnOllama]
    GUI --> Playback[BurnPlayback: native AVPlayerView]
    CLI[burn-inspector CLI] --> Processing
    CLI --> Media
    Media --> Core[BurnCore]
    Processing --> Core
    AI --> Core
    Processing --> Metal[Metal compute kernel]
    Media --> Apple[AVFoundation / ImageIO / CoreText]
```

## Module boundaries

| Target | Responsibility | Dependencies |
| --- | --- | --- |
| `BurnCore` | RGBA value types, options, metrics, sampling and diagnostics, processing protocol | Foundation only |
| `BurnProcessing` | Metal implementation, deterministic CPU reference, background flattening | BurnCore, Metal |
| `BurnMedia` | Image decode/encode, evidence panels, video index/seek/export | BurnCore, AVFoundation, ImageIO, CoreText |
| `BurnPlayback` | Native SwiftUI/AppKit playback surface with explicit AVKit linkage | SwiftUI, AVKit |
| `BurnOllama` | Loopback client, bounded COCO RLE decoding, mask blending | BurnCore, Foundation |
| `BurnInspector` | Application composition, asynchronous state, SwiftUI views, file panels | Service modules |
| `BurnInspectorCLI` | Scriptable cleanup and reproducible benchmarks | Core, processing, media |
| `BurnInspectorTests` | Algorithm, file, GPU and video integration checks | Service modules |

`AppServices` is the composition root. It chooses implementations once and injects protocol existentials. `ImageProcessing`, `InspectionAnalyzing`, `ImageFileServicing`, `VideoFileServicing`, `EvidenceExporting`, `LocalGrounding`, and `MaskCompositing` provide replacement boundaries. Service classes are final; behavior is composed rather than inherited. `PixelImage`, options, metrics and results are value types.

## Concurrency and state

`InspectorViewModel` runs on `MainActor`. It owns document state, tasks, progress and selection. `ProcessingCoordinator` is an actor that serializes preview requests away from the UI. Changes to cleanup options debounce for 120 ms. Cancellation checks and request identifiers prevent an old processing result from replacing a newer document/frame.

The processor is synchronous so a caller can explicitly place it on an actor or worker task. `MetalImageProcessor` has immutable pipeline/queue references and per-call buffers. Its `@unchecked Sendable` conformance reflects Metal's thread-safe command submission and the absence of shared mutable image buffers. A pass waits for its command buffer before reading results; cancellation is checked between GPU passes. The CPU reference also checks cancellation per row.

Export drains video and audio in concurrent tasks with backpressure from the writer. Image buffers are scoped per frame with an autorelease pool. A failed or cancelled export cancels readers/writer and removes only its private temporary output. The final file is replaced only after writer completion. Preview AI masks are scoped to the current frame; they are cleared when parameters or frame change and are never reused across moving video frames.

## Storage and privacy

The app reads local file URLs. Image export uses atomic file writes; MP4 export uses a unique sibling temporary directory and a final move/replacement. Saving to the current source path is rejected. Opening a new document does not modify the source.

No service starts network activity automatically. AI calls are explicit and loopback-only; HTTP redirects are rejected. Ollama receives PNGs only when the user runs local deep cleanup. No remote AI endpoint, telemetry, API key, or account is required.

## Packaging

The repository is an SPM project, also openable in Xcode through `Package.swift`. `scripts/build.sh` produces an optimized executable and copies its SwiftPM Metal resource bundle into a macOS app, then signs it ad hoc. This is a local development build, not a notarized distribution release. The Metal source is compiled by the driver once when the processor initializes.

## Playback crash regression

The 2026-12-07 GUI fix replaces the system SwiftUI `VideoPlayer` overlay with `BurnPlayback.NativeVideoPlayer`, an `NSViewRepresentable` that directly instantiates `AVPlayerView`. The previous executable linked `_AVKit_SwiftUI` without AVKit, and Play aborted while resolving the overlay superclass. `BurnPlayback` explicitly links AVKit; its native controls are hidden so the inspector transport retains playback/seek ownership. The view detaches its player on teardown. A window-mounted test verifies creation, player replacement and teardown.
