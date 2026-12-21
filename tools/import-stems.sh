#!/bin/zsh
# Turn a folder of Logic stem exports (WAV/AIFF) into looping stage music:
#   tools/import-stems.sh car ~/Music/Stems/TheRoadHome
#   tools/import-stems.sh --replace car ~/Music/Stems/TheRoadHome   (swap the stage's music)
# Every song is brought to the same loudness (TARGET_LUFS, default -18), measured with all its stems
# playing. All stems of a song get the same gain, so their balance doesn't change.
#   TARGET_LUFS=-16 tools/import-stems.sh --replace car <folder>   (this song a little louder)
# Writes music/<stage>/*.ogg. File-name order is layer order, so number the stems (1 Base, 2 Drums...).
set -e
setopt extendedglob
REPLACE=0; [[ "$1" == "--replace" ]] && { REPLACE=1; shift; }
STAGE="$1"; SRC="$2"; TARGET="${TARGET_LUFS:--18}"
OUT="${0:A:h}/../music/$STAGE"; OUT="${OUT:A}"
[[ "$STAGE" == (quake|tsunami|sky|bike|car) && -d "$SRC" ]] || {
  echo "Usage: $0 [--replace] <quake|tsunami|sky|bike|car> <folder of WAV/AIFF stems>"; exit 1; }
command -v ffmpeg >/dev/null || { echo "ffmpeg not found (brew install ffmpeg)"; exit 1; }

STEMS=("$SRC"/*.(#i)(wav|aif|aiff)(Nn))
[[ "$TARGET" == -[0-9.]## ]] || { echo "TARGET_LUFS must be a negative number, like -18"; exit 1; }
(( $#STEMS )) || { echo "No WAV or AIFF files in $SRC"; exit 1; }

# every stem must be exactly the same length, or they drift apart when they loop
typeset -A LENS NAMES
typeset -a INPUTS
CHAINS=""; PADS=""; i=0
for f in $STEMS; do
  n=$(ffprobe -v error -select_streams a:0 -show_entries stream=duration_ts,sample_rate -of csv=p=0 "$f")
  LENS[$n]=1
  o="${${(L)f:t:r}//[^a-z0-9]##/_}"
  [[ -z "${NAMES[$o]}" ]] || { echo "Two stems would both be named $o.ogg; rename one"; exit 1; }
  NAMES[$o]="$f"
  printf '%-40s rate,samples %s\n' "${f:t}" "$n"
  # for the loudness check: float stereo, with mono at full level on both sides as Godot plays it
  ch=$(ffprobe -v error -select_streams a:0 -show_entries stream=channels -of csv=p=0 "$f")
  INPUTS+=(-i "$f"); PADS+="[s$i]"
  CHAINS+="[${i}:a:0]aformat=sample_fmts=fltp"
  (( ch == 1 )) && CHAINS+=",pan=stereo|c0=c0|c1=c0"
  CHAINS+="[s$i];"; i=$((i + 1))
done
(( $#LENS == 1 )) || { echo "Stems differ in length or sample rate. Re-export with Range: Export Cycle Range Only and no audio tail."; exit 1; }

OLD=("$OUT"/*.ogg(N))
if (( $#OLD )); then
  (( REPLACE )) || { echo "music/$STAGE already has stems; add --replace to swap them"; exit 1; }
fi
# loudness of the whole song, all stems summed at full level
STATS=$(ffmpeg -hide_banner -nostats $INPUTS \
  -filter_complex "${CHAINS}${PADS}amix=inputs=${i}:normalize=0,ebur128=peak=true" -f null - 2>&1) || true
LUFS=$(print -r -- "$STATS" | awk '$1=="I:"{v=$2} END{print v}')
PEAK=$(print -r -- "$STATS" | awk '$1=="Peak:"{v=$2} END{print v}')
[[ "$LUFS" == -[0-9.]## || "$LUFS" == [0-9.]## ]] && (( LUFS > -60 )) || {
  echo "Couldn't measure the loudness (got '${LUFS:-nothing}'): are the stems silent?"; exit 1; }
GAIN=$(( TARGET - LUFS ))
printf 'full mix %.1f LUFS -> %.1f LUFS: %+.1f dB on every stem (peaks land at %.1f dBFS)\n' $LUFS $TARGET $GAIN $(( PEAK + GAIN ))
(( PEAK + GAIN > 0 )) && echo "Peaks are high for this loudness, so the game's limiter will be audible: calm them in Logic, or use a lower TARGET_LUFS."

# a stem cut off mid-note clicks when it loops. A click is a burst of high frequencies where the
# last sample meets the first, so: is there one, louder than the music around it, that fading out
# the end would remove? (A drum hit on beat 1 is a burst too, but the fade doesn't change that.)
clicks() {
  python3 -I - =(ffmpeg -v error -i "$1" -map 0:a:0 -ac 2 -f f32le -) <<'PY'
import array, sys
W = 132                                             # 3 ms
def burst(x): return sum((x[i + 1] - 2 * x[i] + x[i - 1]) ** 2 for i in range(1, len(x) - 1))
def seam(end, start):
    x = end[-W:] + start[:W]
    return max(burst(x[i:i + W]) for i in range(0, W + 1, 22))
a = array.array("f"); a.frombytes(open(sys.argv[1], "rb").read())
for ch in (list(a[0::2]), list(a[1::2])):
    end, start = ch[-8820:], ch[:8820]              # 0.2 s each side
    faded = end[:-441] + [v * (1 - i / 441) for i, v in enumerate(end[-441:])]
    near = sorted(burst(w[i:i + W]) for w in (end[:-W], start[W:]) for i in range(0, len(w) - W, W))
    now = seam(end, start)
    if abs(ch[0] - ch[-1]) > 0.01 and now > 2 * near[int(len(near) * 0.9)] and now > 10 * seam(faded, start):
        sys.exit(0)
sys.exit(1)
PY
}

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
for o f in ${(kv)NAMES}; do
  FIX=""
  if clicks "$f"; then
    len=$(ffprobe -v error -select_streams a:0 -show_entries stream=duration_ts -of csv=p=0 "$f")
    FIX=",afade=t=out:start_sample=$((len - 441)):nb_samples=441"
    echo "${f:t} is cut off mid-note at the loop point: smoothing its last 10 ms so it doesn't click"
  fi
  ffmpeg -v error -i "$f" -map 0:a:0 -map_metadata -1 -af "aformat=sample_fmts=fltp,volume=${GAIN}dB:precision=float$FIX" -ar 44100 -c:a libvorbis -q:a 5 "$TMP/$o.ogg"
done
mkdir -p "$OUT"
(( $#OLD )) && rm -f $OLD $^OLD.import
mv "$TMP"/*.ogg "$OUT/"
echo "music/$STAGE: ${#STEMS} stems ready"
