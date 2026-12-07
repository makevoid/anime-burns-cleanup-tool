# Validation and measured performance

Validated on 2026-12-07 with an Apple M1 Pro, macOS 27.2.1, Swift 6.4.2, release configuration. Timings are measurements on this machine, not a guarantee for other devices or settings.

## Automated regression coverage

Run `./scripts/test.sh`.

Eleven tests cover:

- Native playback surface mounted in an `NSWindow`: player attachment, replacement, controls ownership and teardown.
- More than 75% synthetic horizontal stripe reduction, with sharp black line-art pixels unchanged.
- CPU/Metal output agreement within one 8-bit level, including both diagnostic maps.
- Multi-pass cleanup, deterministic dither, alpha preservation and a 1×1 image with a larger filter radius.
- Fixed-reference RGB stretch, sine alpha, clamped patch sampling and metrics with no valid tiles.
- Connected-background flattening without changing the interior subject.
- Lossless opaque PNG round trip, orientation of pixel rows, and evidence panel dimensions/encoding.
- Invalid parameters and cooperative cancellation.
- COCO RLE column-major decoding, malformed input rejection, and JSON grounding.
- Protected-point blending, mismatched-mask rejection and loopback-only Ollama endpoints.
- A native H.264 variable-frame-rate fixture with a 90-degree display transform: exact frame count and timestamps, dimensions, duration, seek, export, atomic replacement, source-overwrite rejection, and cancellation after an encoded frame.

The video regression caught two integration issues during development: zero-sample edit/drain markers must not count as frames, and edit-list-adjusted output timestamps must be used instead of raw compressed PTS. The cancellation test also exercises AVFoundation safe-save sidecar cleanup inside a private export directory.

## Provided demo videos

Reproduce with:

```sh
./scripts/validate-demos.sh --export-video
```

Default settings: one pass, radius 32, stride 4, luma/chroma sigma 5.5, dither on, background flattening off, 35 Mbps H.264 output.

| Input | Resolution | Frames / duration | Average GPU-only cleanup per sampled frame | Full export | End-to-end speed |
| --- | --- | --- | --- | --- | --- |
| `invention_of_the_century.mp4` | 1920×1080 | 480 / 20.0 s | 17.6–19.8 ms | 12.12 s | 39.6 fps / 1.65× real time |
| `too_salty.mp4` | 1280×720 | 1764 / 73.5 s | 8.6–9.2 ms | 20.62 s | 85.5 fps / 3.56× real time |

GPU-only measurements warm up the processor, then average five full cleanup calls (including buffer transfer/allocation and synchronization). End-to-end export includes video decode, cleanup, encode, audio copy and MP4 finalization. PNG evidence generation is excluded from the export timing. Other applications were running; no benchmark isolation is claimed.

Frame 240 of the 1080p clip showed stripe score **0.502 → 0.208**; frame 478 showed **0.724 → 0.227**. Frame 882 of the 720p clip showed **0.908 → 0.511**. The first frames and the last sampled frame of `too_salty` are flat/black, so their zero scores do not demonstrate cleanup. Flat-tile populations change after smoothing, so these image statistics are diagnostic rather than a perceptual-quality guarantee.

Extracted originals, cleaned frames, four-column evidence, complete cleaned MP4s, and machine-readable `report.json` files are under `artifacts/<video-name>/`. A 1080p evidence panel was visually inspected; it showed reduced color variation inside broad painted regions while preserving the visible outlines and structures.

## Independent container and audio verification

Both original and cleaned demo files were fully decoded by ffmpeg without errors. ffprobe confirmed unchanged video dimensions, frame counts and video duration, and BT.709 output tags. Both output AAC streams have the same number of packets as their source and byte-identical ADTS packet hashes. Audio track duration metadata differs by less than 1.4 ms due to container time-base quantization; the encoded audio bytes are unchanged.

`artifacts/<video-name>/integrity.json` records the checked stream metadata and hashes. The optional script below repeats decoding, displays metadata, and checks AAC packet identity. It requires ffmpeg/ffprobe; neither is required by the app itself.

```sh
./scripts/verify-video.sh tmp/demo-sources/too_salty.mp4 artifacts/too_salty/cleaned.mp4
```

## Validation boundaries

- The release app builds, packages its Metal resource, and is ad-hoc signed. Initial native UI automation was blocked; the subsequent playback crash was reproduced and the fixed GUI was tested interactively. See the regression record below.
- Ollama parser/compositor/endpoint rules are tested offline. Live Molmo inference has not been validated against a locally installed model.
- The real demo checks cover H.264 + AAC. Other AVFoundation codecs, non-AAC conversion, HDR/color conversion and very large inputs need their own media fixtures.
- This is an 8-bit SDR port. WebM/MKV/AVI normalization is not included. MP4 export retains the first audio track, not subtitles or auxiliary tracks.
- H.264 output is lossy. Temporal consistency and visual preservation across every frame have not been exhaustively scored; inspect the result before using it as a production master.

## GUI playback crash regression (2026-12-07)

The user's crash report and a fresh GUI reproduction both failed immediately after pressing Play. The system log reported `failed to demangle superclass of VideoPlayerView from mangled name 'So12AVPlayerViewC'`. The abort stack entered `_AVKit_SwiftUI` during Swift superclass metadata initialization. The old executable linked `_AVKit_SwiftUI` without AVKit itself.

The fix replaces `VideoPlayer` with the modular `NativeVideoPlayer` wrapper around `AVPlayerView`, with explicit AVKit linkage. The rebuilt executable links AVKit directly and no longer links `_AVKit_SwiftUI`. A regression test mounts the actual playback component inside an `NSWindow`, updates its player, and detaches it. All 11 tests pass.

Verified interactively in the packaged release app:

- Opened `invention_of_the_century.mp4`, pressed Play, and visually confirmed moving video in the native surface.
- Paused at frame 365, stepped to frame 366, resumed playback, and returned to inspection at the final frame without a crash.
- Exported the full 1080p clip from the GUI. The status reported `Saved gui-playback-fix-1080p.mp4 · 39.3 fps`.
- Opened `too_salty.mp4` in the same process, played and paused at frame 89, and switched to the Cleaned split comparison. Metal processing and the rendered comparison were visible.
- Independently decoded the GUI-exported MP4 and checked the AAC packet hash against the source. Both decode successfully and audio packet bytes match.

The fixed app remained running after these checks. Test/build logs and the exported test video are in `artifacts/gui-fix-tests.log`, `artifacts/gui-fix-build.log`, `artifacts/gui-playback-fix-1080p.mp4`, and `artifacts/gui-playback-fix-verification.txt`. This verifies the reported playback crash and the exercised workflows; it does not claim exhaustive UI coverage.
