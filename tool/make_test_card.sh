#!/bin/bash
# Fills a test card with fake "Sony A7 IV" footage for testing Hopper.
#   - real, playable test-pattern clips (with a test tone)
#   - Sony folder layout + XML files, so Hopper names it "Sony A7 IV"
#   - one clip with very loud (clipped) sound and one 1-second clip,
#     so Hopper's health check has something to warn about
#   - 40 photos in DCIM
# Usage:  bash make_test_card.sh                         (5 GB on /Volumes/TEST_CARD)
#         bash make_test_card.sh /Volumes/TEST_CARD 50      (50 GB)
#         bash make_test_card.sh /Volumes/BIG_CARD 100      (100 GB)
#         bash make_test_card.sh /Volumes/ZOOM_H6 2 audio   (a Zoom recorder card: WAV takes)

CARD="${1:-/Volumes/TEST_CARD}"
TARGET_GB="${2:-5}"
KIND="${3:-video}"
case "$TARGET_GB" in ''|*[!0-9]*) echo "Size must be a whole number of GB, e.g. 50"; exit 1;; esac

if [ ! -d "$CARD" ]; then
  echo "Can't find $CARD. Double-click TEST_CARD on your external drive first, then run this again."
  exit 1
fi
case "$CARD" in /Volumes/*) ;; *) echo "That doesn't look like a card (should start with /Volumes/)."; exit 1;; esac

FREE_GB=$(df -g "$CARD" | awk 'NR==2 {print $4}')
if [ "${FREE_GB:-0}" -lt $((TARGET_GB + 1)) ]; then
  echo "Only ${FREE_GB} GB free on $CARD. It needs about $((TARGET_GB + 1)) GB."
  exit 1
fi

# Find FFmpeg: the one Hopper downloaded, or one already installed.
FF=""
for cand in "$(command -v ffmpeg 2>/dev/null)" \
            "$HOME/Library/Application Support/Hopper/ffmpeg/ffmpeg" \
            "$(find "$HOME/Library/Application Support/Hopper" -name ffmpeg -type f 2>/dev/null | head -1)"; do
  if [ -n "$cand" ] && [ -x "$cand" ]; then FF="$cand"; break; fi
done

if [ "$KIND" = "audio" ]; then
  if [ -z "$FF" ]; then echo "Audio cards need FFmpeg (Hopper → Settings → Download FFmpeg)."; exit 1; fi
  echo "Making a Zoom-style recorder card (WAV takes)…"
  ROOT="$CARD/FOLDER01"
  mkdir -p "$ROOT"
  make_take() { # $1 = take number, $2 = seconds, $3 = tone Hz
    local t; t=$(printf "ZOOM%04d" "$1")
    mkdir -p "$ROOT/$t"
    "$FF" -hide_banner -loglevel error -y -f lavfi -i "sine=frequency=$3:sample_rate=48000" -f lavfi -i "sine=frequency=$(( $3 * 3 / 2 )):sample_rate=48000" \
      -filter_complex "[0][1]amerge=inputs=2,volume=0.3" -t "$2" -c:a pcm_s24le "$ROOT/$t/${t}_LR.WAV"
    "$FF" -hide_banner -loglevel error -y -f lavfi -i "sine=frequency=$3:sample_rate=48000" -af "volume=0.3" -t "$2" -c:a pcm_s24le "$ROOT/$t/${t}_Tr1.WAV"
  }
  make_take 1 600 330
  make_take 2 600 440
  make_take 3 300 550
  make_take 4 1 660   # a 1-second take: should show as a tiny clip
  n=5
  while [ "$(du -sk "$CARD" | awk '{print $1 * 1024}')" -lt "$((TARGET_GB * 1024 * 1024 * 1024))" ]; do
    t=$(printf "ZOOM%04d" "$n"); mkdir -p "$ROOT/$t"
    cp "$ROOT/ZOOM0001/ZOOM0001_LR.WAV" "$ROOT/$t/${t}_LR.WAV"
    cp "$ROOT/ZOOM0001/ZOOM0001_Tr1.WAV" "$ROOT/$t/${t}_Tr1.WAV"
    echo "  $t"
    n=$((n + 1))
  done
  echo ""
  echo "Done: $(ls -d "$ROOT"/ZOOM* | wc -l | tr -d ' ') takes on $CARD"
  echo "Now open Hopper. It should show the card as Audio (a Zoom recorder)."
  exit 0
fi

CLIPS="$CARD/PRIVATE/M4ROOT/CLIP"
PHOTOS="$CARD/DCIM/100MSDCF"
mkdir -p "$CLIPS" "$PHOTOS"

xml() { # $1 = clip name without extension, $2 = frames
  cat > "$CLIPS/${1}M01.XML" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<NonRealTimeMeta xmlns="urn:schemas-professionalDisc:nonRealTimeMeta:ver.2.20" lastUpdate="2026-12-11T00:00:00Z">
  <Duration value="$2"/>
  <CreationDate value="2026-12-11T10:00:00Z"/>
  <VideoFormat><VideoFrame videoCodec="AVC_1920_1080_HP@L41" captureFps="25p" formatFps="25p"/></VideoFormat>
  <Device manufacturer="Sony" modelName="ILCE-7M4" serialNo="0000001"/>
</NonRealTimeMeta>
EOF
}

total_bytes() { du -sk "$CARD" | awk '{print $1 * 1024}'; }
TARGET=$((TARGET_GB * 1024 * 1024 * 1024))

if [ -n "$FF" ]; then
  echo "Using FFmpeg: $FF"
  echo "Making 3 test clips (takes a few minutes)…"
  # C0001: 60 s, normal tone
  "$FF" -hide_banner -loglevel error -y -f lavfi -i "testsrc2=size=1920x1080:rate=25" -f lavfi -i "sine=frequency=440:sample_rate=48000" \
    -t 60 -c:v libx264 -preset ultrafast -b:v 60M -minrate 60M -maxrate 60M -bufsize 30M -x264-params "nal-hrd=cbr:force-cfr=1" -pix_fmt yuv420p -c:a aac -b:a 192k -af "volume=0.3" "$CLIPS/C0001.MP4" && xml C0001 1500
  # C0002: 60 s, very loud tone (should show as clipped sound)
  "$FF" -hide_banner -loglevel error -y -f lavfi -i "smptehdbars=size=1920x1080:rate=25" -f lavfi -i "sine=frequency=1000:sample_rate=48000" \
    -t 60 -c:v libx264 -preset ultrafast -b:v 60M -minrate 60M -maxrate 60M -bufsize 30M -x264-params "nal-hrd=cbr:force-cfr=1" -pix_fmt yuv420p -c:a aac -b:a 192k -af "volume=30" "$CLIPS/C0002.MP4" && xml C0002 1500
  # C0003: 1 second (should show as a tiny clip)
  "$FF" -hide_banner -loglevel error -y -f lavfi -i "testsrc=size=1920x1080:rate=25" -f lavfi -i "sine=frequency=660:sample_rate=48000" \
    -t 1 -c:v libx264 -preset ultrafast -b:v 60M -minrate 60M -maxrate 60M -bufsize 30M -x264-params "nal-hrd=cbr:force-cfr=1" -pix_fmt yuv420p -c:a aac -af "volume=0.3" "$CLIPS/C0003.MP4" && xml C0003 25
  echo "Making 40 photos…"
  for i in $(seq 1 40); do
    n=$(printf "DSC%05d" "$i")
    "$FF" -hide_banner -loglevel error -y -f lavfi -i "testsrc2=size=4000x2672:rate=1" -frames:v 1 -q:v 2 "$PHOTOS/$n.JPG"
  done
  SOURCE="$CLIPS/C0001.MP4"
else
  echo "FFmpeg not found (open Hopper → Settings → Download FFmpeg to get real clips)."
  echo "Making placeholder clips instead. Copying works the same; the sound checks won't."
  dd if=/dev/urandom of="$CLIPS/C0001.MP4" bs=1m count=450 2>/dev/null && xml C0001 1500
  for i in $(seq 1 40); do
    dd if=/dev/urandom of="$PHOTOS/$(printf "DSC%05d" "$i").JPG" bs=1k count=3000 2>/dev/null
  done
  SOURCE="$CLIPS/C0001.MP4"
fi

# Fill up to ~5 GB with more clips (copies of C0001 under new names).
n=4
while [ "$(total_bytes)" -lt "$TARGET" ]; do
  name=$(printf "C%04d" "$n")
  cp "$SOURCE" "$CLIPS/$name.MP4"
  xml "$name" 1500
  echo "  $name.MP4  ($(( $(total_bytes) / 1024 / 1024 / 1024 )) GB so far)"
  n=$((n + 1))
done

echo ""
echo "Done: $(( $(total_bytes) / 1024 / 1024 )) MB on $CARD"
echo "  $(ls "$CLIPS"/*.MP4 | wc -l | tr -d ' ') clips, $(ls "$PHOTOS"/*.JPG | wc -l | tr -d ' ') photos"
echo "Now open Hopper. It should show the card as a Sony A7 IV."
