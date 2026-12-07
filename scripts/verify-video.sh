#!/bin/bash
# Optional independent validation. ffmpeg/ffprobe are test-only, not app dependencies.
set -euo pipefail
if [ "$#" -ne 2 ]; then
  printf 'Usage: %s ORIGINAL.mp4 CLEANED.mp4\n' "$0" >&2
  exit 2
fi
for tool in ffmpeg ffprobe shasum; do
  command -v "$tool" >/dev/null || { printf 'Missing optional validation tool: %s\n' "$tool" >&2; exit 1; }
done
for media in "$1" "$2"; do
  ffmpeg -v error -i "$media" -f null -
  ffprobe -v error -show_entries stream=codec_name,codec_type,width,height,nb_frames,duration,start_time,color_space,color_transfer,color_primaries -of json "$media"
done
source_hash="$(ffmpeg -v error -i "$1" -map 0:a:0 -c copy -f adts - | shasum -a 256 | cut -d ' ' -f 1)"
output_hash="$(ffmpeg -v error -i "$2" -map 0:a:0 -c copy -f adts - | shasum -a 256 | cut -d ' ' -f 1)"
if [ "$source_hash" != "$output_hash" ]; then
  printf 'Audio packet hashes differ. This check expects AAC passthrough.\n' >&2
  exit 1
fi
printf 'Both videos decoded; AAC packet bytes match: %s\n' "$source_hash"
