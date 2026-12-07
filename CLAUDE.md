# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Burn Inspector: a native macOS (14+) SwiftUI/Metal app and CLI that inspects and removes subtle chromatic stripes / AI-generation "burn" from images and videos. It is a Swift port of the MIT-licensed JS/Electron reference checked out (read-only, gitignored) in `tmp/burn-inspector`; algorithms and the Molmo grounding format come from there. No third-party Swift packages, Node, Python or ffmpeg are used by the app.

## Commands

Always build/test in **release** mode — the CPU reference and video export are too slow in debug.

```sh
./scripts/build.sh          # swift build -c release + package/ad-hoc-sign dist/Burn Inspector.app
./scripts/run.sh            # build.sh then open the app
./scripts/test.sh           # swift test -c release (GPU tests need Metal)
swift test -c release --filter ProcessingTests/testMultiplePassesDitherAndSmallImages   # single test
./scripts/cli.sh <image|frame|video|demo> ...   # build + run the headless `burn-inspector` CLI; no args prints usage
./scripts/validate-demos.sh [--export-video]    # runs `demo` on tmp/demo-sources/*.mp4 → artifacts/<name>/
./scripts/verify-video.sh ORIGINAL.mp4 CLEANED.mp4  # optional ffmpeg/ffprobe decode + AAC packet-identity check
```

GUI testing without stealing focus: the user may have `dist/Burn Inspector.app` running, so build a separate bundle and launch it in the background (launching the bare executable from a shell activates it):

```sh
APP_DIR=/path/to/scratch/BurnTest.app ./scripts/build.sh
open -g -n --env BURN_INSPECTOR_BACKGROUND=1 /path/to/scratch/BurnTest.app --args /abs/path/to/media.png
```

`BURN_INSPECTOR_BACKGROUND=1` skips the app's own activation in `ApplicationLifecycle`; a trailing file path argument (or Finder "Open With") opens that file. Capture with `screencapture -o -l<windowID>`; the window owner name is "Burn Inspector".

`tmp/`, `artifacts/`, `dist/` are gitignored. Never modify `tmp/burn-inspector` or the source media in `tmp/demo-sources`.

## Architecture

SwiftPM package (`Package.swift`, Swift 6 tools, **Swift 5 language mode**). Targets and their allowed dependencies:

- `BurnCore` — Foundation only. `PixelImage` (8-bit sRGB RGBA, straight alpha, top-left origin), `CleanupOptions`, metrics, `InspectionAnalyzer` (RGB levels, sine bands, patch sampling, stripe score), and the service protocols (`ImageProcessing`, `InspectionAnalyzing`, …).
- `BurnProcessing` — `MetalImageProcessor` (kernel in `Resources/Bilateral.metal`, loaded from `Bundle.module` and compiled at runtime), `CPUImageProcessor` (deterministic reference), `BackgroundFlattener`. CPU and Metal must agree within 1 level — tests enforce this, so change the kernel and the CPU reference together.
- `BurnMedia` — ImageIO decode/encode, evidence panels, `VideoFileService` (frame index from sample metadata using *output* PTS, AVAssetImageGenerator seek, H.264 export with AAC passthrough).
- `BurnOllama` — loopback-only Ollama/Molmo client, COCO RLE decoding, mask compositing.
- `BurnPlayback` — `NativeVideoPlayer` (`NSViewRepresentable` around `AVPlayerView`, explicitly links AVKit). Do **not** reintroduce SwiftUI's `VideoPlayer`: it caused a Play-button crash (`_AVKit_SwiftUI` superclass demangle failure).
- `BurnInspector` (GUI executable) — `AppServices` (composition root in `ProcessingCoordinator.swift`) injects protocol existentials; `InspectorViewModel` is `@MainActor` and owns all document/task state; `ProcessingCoordinator` is an actor serializing preview processing; views are `InspectorView` (canvas, toolbar, floating video transport, status bar), `InspectorSidebar` (trailing `.inspector` Form; secondary options in collapsible groups) and `SettingsView` (⌘, — export bitrate and Ollama config, persisted to UserDefaults by the view model). UI direction: minimal, native macOS; keep minor options behind disclosures, menus or Settings rather than always visible.
- `BurnInspectorCLI` (`burn-inspector` executable) — Core + Processing + Media only. Requires Metal unless `--cpu`.

Key invariants:
- Option changes debounce 120 ms; request IDs + cancellation stop stale results from replacing a newer document/frame.
- Processors are synchronous; cancellation is checked between GPU passes / per CPU row.
- Outputs are written atomically (video via a unique sibling temp dir, then move). Writing to the source path is rejected.
- AI masks apply only to the current image/frame and are discarded when options or the frame change; video export never uses them. No network activity except explicit loopback Ollama calls.

Further detail: `docs/architecture.md`, `docs/classes.md`, `docs/processing.md` (pipeline equations and defaults), `docs/usage.md`, `docs/validation.md` (test coverage, benchmarks, known limits).
