#!/bin/sh
# Records docs/demo.mp4 and docs/demo.gif from the real app with made-up events. Needs ffmpeg, numpy and the artwork.
# Nothing is saved: it runs on its own socket, raises its Pokémon only in memory and puts the dialogue skin back.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo 0025 > "$work/choice"
swift build
POKEPOP_CHOICE="$work/choice" POKEPOP_SOCKET="$work/pet.sock" .build/debug/pokepop record-demo "$work/frames"
# Cries recorded from the games are optional and never committed: put <number>.ogg files in ~/.pokepop/cries.
cries="${POKEPOP_CRIES:-$HOME/.pokepop/cries}"
mkdir -p "$work/cries"
for f in "$cries"/*.ogg; do
  if [ -f "$f" ]; then ffmpeg -v error -y -i "$f" -ar 44100 -ac 1 "$work/cries/$(basename "$f" .ogg).wav"; fi
done
python3 docs/demo-audio.py "$work/frames/cues.txt" "$work/sound.wav" "$work/cries"
in="-f concat -safe 0 -i $work/frames/frames.txt"
ffmpeg -v error -y $in -i "$work/sound.wav" -vf "fps=30,format=yuv420p" -c:v libx264 -preset slow -crf 20 \
  -c:a aac -b:a 160k -shortest -movflags +faststart docs/demo.mp4
# The GIF goes through a lossless file first: straight from the frame list, ffmpeg stops it after a few seconds.
# 800 wide at 12 frames a second keeps it under GitHub's size limit for images in a README.
ffmpeg -v error -y $in -vf "fps=12,scale=800:-1:flags=lanczos" -c:v ffv1 "$work/gif.mkv"
ffmpeg -v error -y -i "$work/gif.mkv" -vf "split[a][b];[a]palettegen=max_colors=96:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" docs/demo.gif
ls -lh docs/demo.mp4 docs/demo.gif
