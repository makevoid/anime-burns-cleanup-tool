# Architecture

AnimeBurnsCleanupTool is a native macOS application composed of independent Swift Package Manager targets. SwiftUI owns presentation; framework-specific I/O and processing live behind service protocols. The port does not embed the JavaScript app or start a local web server.

```mermaid
flowchart TD
    GUI[AnimeBurnsCleanupTool: SwiftUI views + ViewModel] --> Services[AppServices composition root]
    Services --> Coordinator[ProcessingCoordinator actor]
    Coordinator --> Processing[BurnProcessing]
    Services --> Media[BurnMedia]
    GUI --> Playback[BurnPlayback: native AVPlayerView]
    CLI[anime-burns-cleanup-tool CLI] --> Processing
    CLI --> Media
    Media --> Core[BurnCore]
    Processing --> Core
    Processing --> Metal[Metal compute kernel]
    Media --> Apple[AVFoundation / ImageIO]
```

## Module boundaries

| Target | Responsibility | Dependencies |
| --- | --- | --- |
| `BurnCore` | RGBA value types, options, metrics, sampling and diagnostics, processing protocol | Foundation only |
| `BurnProcessing` | Metal implementation, deterministic CPU reference, background flattening | BurnCore, Metal |
| `BurnMedia` | Image decode/encode, video index/seek/export | BurnCore, AVFoundation, ImageIO |
| `BurnPlayback` | Native SwiftUI/AppKit playback surface with explicit AVKit linkage | SwiftUI, AVKit |
| `AnimeBurnsCleanupTool` | Application composition, asynchronous state, SwiftUI views, file panels | Service modules |
| `AnimeBurnsCleanupToolCLI` | Scriptable cleanup and reproducible benchmarks | Core, processing, media |
| `AnimeBurnsCleanupToolTests` | Algorithm, file, GPU and video integration checks | Service modules |

`AppServices` is the composition root. It chooses implementations once and injects protocol existentials. `ImageProcessing`, `InspectionAnalyzing`, `ImageFileServicing`, and `VideoFileServicing` provide replacement boundaries. Service classes are final; behavior is composed rather than inherited. `PixelImage`, options, metrics and results are value types.

## Concurrency and state

`InspectorViewModel` runs on `MainActor`. It owns document state, tasks, progress and selection. `ProcessingCoordinator` is an actor that serializes preview requests away from the UI. Changes to cleanup options debounce for 120 ms. Cancellation checks and request identifiers prevent an old processing result from replacing a newer document/frame.

The processor is synchronous so a caller can explicitly place it on an actor or worker task. `MetalImageProcessor` has immutable pipeline/queue references and per-call buffers. Its `@unchecked Sendable` conformance reflects Metal's thread-safe command submission and the absence of shared mutable image buffers. A pass waits for its command buffer before reading results; cancellation is checked between GPU passes. The CPU reference also checks cancellation per row.

Export drains video and audio in concurrent tasks with backpressure from the writer. Image buffers are scoped per frame with an autorelease pool. A failed or cancelled export cancels readers/writer and removes only its private temporary output. The final file is replaced only after writer completion.

## Storage and privacy

The app reads local file URLs. Image export uses atomic file writes; MP4 export uses a unique Foundation item-replacement directory on the destination volume and a final move/replacement. This supports sandbox save-panel grants without requesting access to arbitrary sibling paths. Saving to the current source path is rejected. Opening a new document does not modify the source.

All processing runs locally without network services, downloaded models, telemetry, API keys, or accounts.

## Packaging

The repository has a Swift package and a native application project, `AnimeBurnsCleanupTool.xcodeproj`, which links the local package libraries for signed Mac App Store archives. See [Xcode setup](xcode.md). `scripts/build.sh` produces an optimized executable, copies only the named SwiftPM Metal resource bundle, license notice, and privacy manifest into a fresh macOS app, then signs it ad hoc and verifies the bundle allowlist. This is a local development build, not a distribution release. The Metal source is compiled by the driver once when the processor initializes.

## Playback crash regression

The 2026-12-07 GUI fix replaces the system SwiftUI `VideoPlayer` overlay with `BurnPlayback.NativeVideoPlayer`, an `NSViewRepresentable` that directly instantiates `AVPlayerView`. The previous executable linked `_AVKit_SwiftUI` without AVKit, and Play aborted while resolving the overlay superclass. `BurnPlayback` explicitly links AVKit; its native controls are hidden so the inspector transport retains playback/seek ownership. The view detaches its player on teardown. A window-mounted test verifies creation, player replacement and teardown.
