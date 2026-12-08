# AnimeBurnsCleanupTool for macOS

A native SwiftUI / Metal port of the Burn Inspector reference in `tmp/burn-inspector`. Inspect and reduce subtle chromatic stripes and AI generation burn in images and videos, locally on your Mac.

```sh
./scripts/run.sh
```

Requires macOS 14+, Xcode with its Swift toolchain selected, and a Metal-capable GPU for accelerated processing. No Node, Electron, Python, ffmpeg, or downloaded Swift packages are required to run the app. The GUI clearly identifies a CPU fallback if Metal cannot initialize; the CLI requires Metal unless `--cpu` is explicitly provided.

- RGB levels, natural-color enhancement, residual maps, sine-band inspection, and cleaned output.
- One to three edge-preserving cleanup passes, dither, optional connected-background flattening.
- Before/after split, pixel sampling, 100%/200% zoom, PNG exports.
- Exact video frame indexing and stepping, original playback, H.264 MP4 export with audio.
- Separate core, processing, media, playback, GUI, and CLI targets with injectable protocol-based services.

See [usage and scripts](docs/usage.md), [architecture](docs/architecture.md), [class reference](docs/classes.md), [processing pipeline](docs/processing.md), and [validation](docs/validation.md).

For Xcode development and Mac App Store / TestFlight distribution, open **`AnimeBurnsCleanupTool.xcodeproj`** and select the **AnimeBurnsCleanupTool** scheme. See [Xcode setup and publishing](docs/xcode.md) for signing, the app icon, archiving, and bundle verification. The app target uses Release builds and App Sandbox; test/demo assets are excluded from the bundle.

```sh
./scripts/test.sh
./scripts/validate-demos.sh --export-video
./scripts/cli.sh video input.mp4 output-cleaned.mp4 --passes 2
```

Demo results are written to ignored `artifacts/` folders; source media in `tmp/demo-sources` is preserved. The packaged app is `dist/AnimeBurnsCleanupTool.app`.

Algorithms are adapted from the MIT-licensed reference by yzrkbys. See [third-party license](THIRD_PARTY_LICENSES.txt). The original checkout under `tmp/` is unchanged.
