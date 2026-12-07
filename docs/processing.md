# Processing pipeline

## Pixel contract

Images are represented as 8-bit sRGB RGBA with straight alpha and a top-left origin. ImageIO import applies EXIF orientation. CoreGraphics renders into sRGB premultiplied RGBA, followed by unpremultiplication; very low-alpha colors can incur the usual 8-bit conversion rounding. Alpha bytes pass through the cleanup and diagnostic filters. Transparent tiles are excluded from metrics.

This is an SDR inspection tool. HDR/high-bit-depth/wide-gamut input is reduced to the working 8-bit representation. For faithful source-master preservation, retain the original and use SDR copies for this workflow.

## Inspection

1. Clicking the image selects a patch median. Samples must be within 18 levels of the center in every channel; the default patch is 25×25 pixels.
2. RGB levels apply `(channel − reference) × gain + 128`. No spatial filter is applied. Both sides of an evidence row use the same original reference and gain.
3. Natural-color and residual maps compare a small 3×3 Gaussian estimate against the bilateral base. They are visual diagnostics, not unmodified evidence.
4. Sine bands transform luma with a configurable sinusoidal period to reveal contour steps.
5. Re-inspection runs the chosen diagnostic on the cleaned pixels. The original remains available for the split view.

## Cleanup

The Metal kernel and CPU reference use the equations from the source implementation:

- Convert RGB to YCbCr.
- Estimate local luma range in a 3×3 neighborhood. Protection ramps from zero at range 8 to full at range 18, retaining line art and text edges.
- Sample a reflected-border square neighborhood with default radius 32 and stride 4. Bilateral weights combine spatial distance and independently controlled luma/chroma differences.
- Blend the bilateral base with the original according to edge protection.
- Convert back to RGB and, on the final pass only, optionally add deterministic sub-LSB triangular dither of amplitude 0.45.
- Repeat for one to three passes. Diagnostic maps describe the first pass on the inspected source, matching the reference.
- Optionally flatten a border-connected, corner-median-matched background and retain a one-pixel feather at its edges.

The Metal path processes pixels in parallel and uses shared GPU buffers. MP4 export requests cleanup only, avoiding allocation and computation of full diagnostic maps. No frames are written as intermediate PNGs. Encoder backpressure bounds the number of outstanding buffers. Radius and pass count have a significant cost: doubling the radius roughly quadruples neighborhood samples; three passes approximately triple filter work.

## Video

`VideoFileService.open` indexes compressed sample metadata without decoding every frame. It ignores zero-sample boundary/drain markers and non-displayed samples. `CMSampleBufferGetOutputPresentationTimeStamp` applies edit-list offsets; raw compressed PTS can be shifted by B-frame reordering. This distinction is covered by the variable-frame-rate regression fixture.

The scrubber uses actual presentation timestamps rather than `frame / nominalFPS`. `AVAssetImageGenerator` applies the preferred display transform and uses zero seek tolerance. Original playback uses `AVPlayer`; pausing selects the nearest indexed frame for inspection.

Export streams decoded BGRA buffers through the Metal processor, then submits cleaned buffers to the H.264 writer. It preserves presentation timestamps, duration, encoded dimensions and preferred orientation. The writer receives BT.709 color metadata. H.264 re-encoding is lossy; the default 35 Mbps minimizes added banding. The first AAC audio track is passed through; other supported audio is converted to stereo AAC at 192 kbps. Additional audio tracks, subtitles, chapters and auxiliary tracks are not copied.

Video output is first completed at a unique sibling temporary directory. Cancellation or errors preserve the existing destination. Input and output cannot name the same source file. MP4 export uses standard cleanup parameters; per-frame AI masks are deliberately not reused for video export.

## Optional local AI

On explicit request, `OllamaClient` checks the local endpoint and installed model. The port follows the reference's version gate (0.40.20+) and JSON grounding contract; it does not install or download models.

1. Request clothing/skin segmentation on the original PNG.
2. If no masks are returned, request hotspot points on the residual image.
3. Request protection points for eyes, mouths, cheek blush and text.
4. Build a strong three-pass result (radius 48, luma sigma 7.5, configurable deep chroma sigma).
5. Blend strong/gentle outputs through validated semantic masks, optional connected background, and edge-stopped hotspot growth.
6. Carve smooth protection halos around facial/text points. Magenta in the overlay marks stronger cleanup; green marks protection.

Mask dimensions must match the frame exactly. The RLE parser rejects truncated, oversized, negative or incomplete runs. Changing normal cleanup settings or seeking to another frame discards AI results. Model availability and output quality depend on the locally installed Ollama build.
