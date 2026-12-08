<p align="center">
  <a><img src="Xcode/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" alt="AnimeBurnsCleanupTool app icon" width="128" height="128"></a>
</p>

<h1 align="center">AnimeBurnsCleanupTool for macOS</h1>

<p align="center">
A native macOS app and command-line tool for inspecting and reducing subtle chromatic stripes and AI generation burn in images and videos. Built with SwiftUI, Metal, and Apple's media frameworks. All processing runs locally; media is never uploaded.
</p>

The processing algorithms are adapted from [Burn Inspector](https://github.com/yzrkbys/burn-inspector) by yzrkbys. This repository builds independently; you do not need the original JavaScript/Electron project.

## Features

- RGB levels, natural-color enhancement, residual maps, sine-band inspection, and cleaned output.
- One to three edge-preserving cleanup passes, dither, optional connected-background flattening.
- Before/after split, pixel sampling, 100%/200% zoom, PNG exports.
- Exact video frame indexing and stepping, original playback, H.264 MP4 export with audio.
- Separate core, processing, media, playback, GUI, and CLI targets with injectable protocol-based services.

## Build and run

Requires macOS 14 or later and Xcode with a Swift 6 toolchain selected. Metal acceleration requires a compatible GPU. The GUI identifies a CPU fallback if Metal cannot initialize; the CLI requires Metal unless you pass `--cpu`.

From the repository root:

```sh
./scripts/run.sh
```

This builds in Release mode, packages an ad-hoc-signed app at `dist/AnimeBurnsCleanupTool.app`, and launches it. No Apple Developer account is needed for this local build. To build without launching, use `./scripts/build.sh`.

No Node, Electron, Python, ffmpeg, downloaded Swift packages, demo media, or reference checkout is required to build or run the app. Always use Release builds: CPU processing and video export are too slow in Debug.

## Xcode and publishing

Open **`AnimeBurnsCleanupTool.xcodeproj`**, select the **AnimeBurnsCleanupTool** scheme and **My Mac**, then choose Product → Run. Open the project to build the native app bundle; opening `Package.swift` alone loads the Swift package. The shared app scheme uses Release builds and App Sandbox.

The checked-in signing team and `com.makevoid.anime-burns-cleanup-tool` bundle identifier belong to this project's publisher. For your own signed build or distribution, select your team in Signing & Capabilities and use a bundle identifier registered to your account. The script build above uses ad-hoc signing and does not depend on the publisher's credentials.

See [Xcode setup and publishing](docs/xcode.md) for unsigned archive verification, signing, version numbers, and Mac App Store / TestFlight uploads. App resources are explicitly allowlisted: tests, demo media, documentation, and development artwork files are excluded. Build outputs and personal Xcode workspace state are gitignored; the shared project and scheme are committed.

## Tests and command-line usage

```sh
./scripts/test.sh
./scripts/cli.sh video input.mp4 output-cleaned.mp4 --passes 2
```

The test script runs the Release test suite, including CPU/Metal comparisons and video export checks. GPU tests require Metal. Run `./scripts/cli.sh` without arguments for CLI usage.

Optional demo validation uses your own `.mp4` files in `tmp/demo-sources/`:

```sh
./scripts/validate-demos.sh --export-video
```

Demo inputs are not included in the repository. Results go to ignored `artifacts/` folders; source media is preserved. The ignored `tmp/burn-inspector` path mentioned in development notes is only an optional local upstream reference.

## Documentation

See [usage and scripts](docs/usage.md), [architecture](docs/architecture.md), [class reference](docs/classes.md), [processing pipeline](docs/processing.md), and [validation](docs/validation.md).

## License and attribution

Licensed under the [MIT License](LICENSE), copyright © 2026 Francesco Canessa.

The adapted algorithms retain the upstream MIT copyright and permission notice for yzrkbys in [THIRD_PARTY_LICENSES.txt](THIRD_PARTY_LICENSES.txt). Keep both notices when redistributing the source.
