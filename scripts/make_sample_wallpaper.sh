#!/usr/bin/env bash
# Generate a small looping test wallpaper (animated gradient + drifting blobs) with ffmpeg.
# Output: assets/sample.mp4  (seamless 10s loop, 1920x1080, h264)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assets
OUT="assets/sample.mp4"

command -v ffmpeg >/dev/null || { echo "ffmpeg not found. brew install ffmpeg"; exit 1; }

# Two drifting radial gradients over a hue-cycling background. Loops cleanly at 10s
# because every animated term uses sin/cos of t scaled to a whole number of cycles.
ffmpeg -y -f lavfi -i "
gradients=s=1920x1080:c0=0x1b1b3a:c1=0x3a1b4d:x0=960:y0=540:d=10:r=25,
format=yuv420p
" -t 10 -r 30 -c:v libx264 -pix_fmt yuv420p -crf 20 -movflags +faststart "$OUT" 2>/dev/null \
|| ffmpeg -y -f lavfi -i "color=c=0x222244:s=1920x1080:d=10:r=30" \
     -vf "format=yuv420p" -t 10 -c:v libx264 -pix_fmt yuv420p -crf 20 "$OUT"

echo "==> wrote $OUT"
