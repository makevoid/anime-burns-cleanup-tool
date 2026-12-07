# Usage and scripts

## Start the native app

From the repository root:

```sh
./scripts/run.sh
```

The script builds an optimized release app, packages the Metal resource, signs it ad hoc, and opens `dist/Burn Inspector.app`. Subsequent launches can open that app directly. To build without opening it:

```sh
./scripts/build.sh
```

Use Xcode's selected Swift toolchain (`xcode-select -p`). The package requires Swift 6 tools, builds in Swift 5 language mode, and targets macOS 14+. No external package installation is required. Release mode matters for video conversion and the CPU reference.

## Inspector workflow

The window is a canvas with a trailing inspector (toggle with the toolbar button or ⌃⌘I). Rarely changed options are folded away: **Fine-Tune**, **Evidence Spots** and **Local AI Deep Clean** are collapsible in the inspector, and export quality and Ollama configuration live in **Settings** (⌘,).

1. Use the **+** toolbar button, ⌘O, drag a media file into the window, paste an image with ⌘V, or open a file with the app from Finder.
2. The image opens in **Cleaned** with a before/after divider; drag the handle on the image to compare. Toggle comparison with the toolbar button or ⌘K.
3. Choose **Strength** (Light / Medium / Strong = one to three passes). Expand **Fine-Tune** for radius, chroma σ, luma σ, dither, and background flattening.
4. Choose **Inspect** for diagnostics; the menu beside it switches between **RGB levels**, **Color boost**, **Residual map** and **Sine bands**, and can inspect the cleaned result. Only the controls for the active diagnostic are shown. In RGB levels, click a flat region to set the reference color.
5. Zoom from the toolbar or View menu: Fit ⌘0, 100% ⌘1, 200% ⌘2.
6. Add up to four evidence spots. The toolbar **Export** menu (or ⌘S for the cleaned image) saves the cleaned PNG, current view, or a four-column evidence PNG. A report uses the selected point if none were saved.

Image codecs depend on the macOS ImageIO decoder (PNG/JPEG/WebP and supported native formats). PNG preserves subtle source variation better than JPEG. Very large inputs are limited to 80 megapixels and may still exceed available GPU/system memory.

## Video workflow

Open an MP4/MOV using a codec supported by AVFoundation. A floating transport bar shows play/pause, single-frame steps and an exact-frame scrubber driven by the real frame index. ← / → step one frame, ⇧← / ⇧→ step ten, Space plays the original; pausing inspects the nearest frame.

**Export Cleaned Video…** in the inspector (or ⇧⌘E) processes the complete video with the current standard cleanup settings. Choose 20, 35 or 50 Mbps in Settings › Export. Progress and cancellation are shown in the status bar. Audio is retained as described in [processing](processing.md). The current frame can also be saved as PNG or an evidence panel.

WebM/MKV/AVI and codecs outside AVFoundation support are not normalized automatically. Convert them to a supported MP4/MOV with your preferred converter first. H.264 export currently requires even dimensions. Optional AI deep cleanup applies to the current frame only.

## Local AI

Set the Ollama URL, Molmo model name and deep-clean strength/protection in Settings › Local AI, and use **Check Connection** there. The endpoint must be loopback (default `http://127.0.0.1:11434`). In the inspector, expand **Local AI Deep Clean** and press **Deep Clean** to run segmentation/protection on the selected image or frame. **Show Mask** displays the affected regions; **Reset** returns to standard cleanup. No model is installed automatically.

## Command-line scripts

| Script | Purpose |
| --- | --- |
| `scripts/run.sh` | Build release `.app`, then open it |
| `scripts/build.sh` | Build CLI/GUI, package resources and sign local `.app` (`APP_DIR=…` overrides the destination) |
| `scripts/test.sh` | Release-mode unit and native media integration tests; requires Metal for GPU tests |
| `scripts/cli.sh` | Build and invoke the headless CLI with supplied arguments |
| `scripts/validate-demos.sh` | Process three frames from each `tmp/demo-sources/*.mp4`, save PNG evidence and JSON timings |
| `scripts/validate-demos.sh --export-video` | Also process each entire demo video and report end-to-end FPS |
| `scripts/verify-video.sh INPUT OUTPUT` | Optional ffmpeg/ffprobe decode, metadata and AAC-packet verification |

```sh
# Clean an image using Metal.
./scripts/cli.sh image source.png cleaned.png

# Extract and clean exact video frame 120.
./scripts/cli.sh frame source.mp4 frame-120.png --frame 120

# Clean all frames and preserve audio.
./scripts/cli.sh video source.mp4 cleaned.mp4 --passes 2 --radius 48 --bitrate 35000000

# Inspect a video and generate a reproducible local benchmark report.
./scripts/cli.sh demo source.mp4 artifacts/my-demo --export-video

# Explicit CPU reference, primarily for diagnosis.
./scripts/cli.sh image source.png cpu-cleaned.png --cpu
```

CLI defaults: Metal required, one pass, radius 32, stride 4, luma/chroma sigma 5.5, dither enabled, background flattening off. CLI destinations are explicitly supplied and may replace existing output files; source-path overwrite is rejected. Invalid numeric options return a nonzero exit code. Run without arguments for the command synopsis.

`artifacts/<demo-name>/` contains extracted originals, cleaned frames, evidence PNGs, `report.json`, and optional `cleaned.mp4`. Source inputs are never deleted. Artifacts, builds and temporary reference files are gitignored.
