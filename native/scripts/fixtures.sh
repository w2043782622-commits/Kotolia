#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/fixtures
cp tests/contracts/caption-scheduling.json build/fixtures/
cd build/fixtures
tone() {
    ffmpeg -v error -y -f lavfi -i 'sine=f=440:r=48000:d=3' \
        -af 'volume=0.55+0.45*sin(5*t):eval=frame' "$@"
}
tone -c:a aac -movflags +faststart tone.mp4
tone -c:a aac -movflags +frag_keyframe+empty_moov fragmented.mp4
tone -c:a libopus tone.webm
tone -c:a aac tone.flv
tone -c:a aac -f mpegts tone.ts
ffmpeg -v error -y -f lavfi -i 'sine=f=440:r=16000:d=15' -c:a aac -b:a 48k -f mpegts live-tone.ts
ffmpeg -v error -y -f lavfi -i 'testsrc2=size=640x360:rate=24:duration=3' \
    -c:v libx264 -preset ultrafast -an silent.mp4
ffmpeg -v error -y -i silent.mp4 -i tone.mp4 -map 0:v -map 1:a -c copy -movflags +faststart clip.mp4

# A playlist may begin with a video-only lead-in before the first audio PMT.
ffmpeg -v error -y -i silent.mp4 -t 1.25 -c:v copy -f mpegts prefix.ts
ffmpeg -v error -y -i clip.mp4 -c copy -output_ts_offset 1.25 -f mpegts rest.ts
cat prefix.ts rest.ts > late-audio.ts
