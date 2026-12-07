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

1. Use **Open**, ⌘O, drag a media file into the window, or paste an image with ⌘V.
2. Choose **RGB levels**, then click a flat region to establish its reference color. Increase gain to expose subtle color differences.
3. Select **Color boost**, **Residual map** or **Sine bands** for broader inspection.
4. Tune **Radius**, **Chroma σ**, **Luma σ**, and **Passes**. Start with the defaults; increase chroma sigma for stronger color streaks and radius for broader bands.
5. Choose **Cleaned**, use the comparison slider, and toggle **Re-inspect cleaned** to inspect the result with the same diagnostics. Fit, 100%, and 200% zoom are available.
6. Add up to four evidence spots. Export the cleaned PNG, current diagnostic PNG, or a labeled four-column evidence PNG. A report uses the selected spot if none were saved.

Image codecs depend on the macOS ImageIO decoder (PNG/JPEG/WebP and supported native formats). PNG preserves subtle source variation better than JPEG. Very large inputs are limited to 80 megapixels and may still exceed available GPU/system memory.

## Video workflow

Open an MP4/MOV using a codec supported by AVFoundation. The actual frame index drives the scrubber, `−10f`, `−1f`, `+1f`, and `+10f` controls. Left/right arrows step one frame. Space starts/stops original playback; pause to inspect the nearest frame.

Use **Clean all frames → MP4** to process the complete video with current standard cleanup settings. Choose 20, 35 or 50 Mbps. Progress and cancellation are shown at the bottom. Audio is retained as described in [processing](processing.md). The current frame can also be saved as PNG or an evidence panel.

WebM/MKV/AVI and codecs outside AVFoundation support are not normalized automatically. Convert them to a supported MP4/MOV with your preferred converter first. H.264 export currently requires even dimensions. Optional AI deep cleanup applies to the current frame only.

## Local AI

Expand **Local AI deep cleanup**, enter a locally installed Molmo model name, and check Ollama. The endpoint must be loopback (default `http://127.0.0.1:11434`). **Deep clean** runs segmentation/protection and updates the selected image. **AI mask** displays the affected regions. **Reset AI result** returns to standard cleanup. No model is installed automatically.

## Command-line scripts

| Script | Purpose |
| --- | --- |
| `scripts/run.sh` | Build release `.app`, then open it |
| `scripts/build.sh` | Build CLI/GUI, package resources and sign local `.app` |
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
