#!/bin/bash
# Rendered regression check for the graphics presets. The headless test suites
# cannot see rendering, so this takes a real gameplay screenshot at each
# quality preset, then one busy service picture of each place at High
# (tools/dev/gd.sh shot, software renderer: allow 10-15 minutes in all), and
# fails when a picture is blurred, drastically softer than the others, or
# nearly one colour (a black or blank screen).
#
#   tools/dev/render_check.sh [outdir]      (default: a temp folder, kept)
#   PRESETS="high ultra" tools/dev/render_check.sh    check only some presets
#   PLACES="" tools/dev/render_check.sh               skip the per-place pictures
#
# Sharpness is the mean edge energy (x100) of the middle of the picture, where
# the camera is in focus: `convert -crop 850x400+250+250 -colorspace Gray
# -edge 1`. Healthy pictures measure 5 to 11 (Low and Medium are higher because
# of their upscaler or lack of anti-aliasing); a picture blurred everywhere, as
# High was when 2x MSAA broke the depth-of-field, measures about 1.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
OUT="${1:-$(mktemp -d /tmp/render_check.XXXXXX)}"
mkdir -p "$OUT"
PRESETS="${PRESETS:-low medium high ultra}"
MIN_SHARP="${MIN_SHARP:-3.0}"       # absolute floor for the central edge energy
MIN_RATIO="${MIN_RATIO:-0.55}"      # a preset may be at most this much softer than the median
MIN_SPREAD="${MIN_SPREAD:-6.0}"     # whole-picture standard deviation (x100); a blank screen is near 0
CROP="850x400+250+250"
export TMO="${TMO:-600}"   # each software-rendered shot may take minutes on a busy machine
command -v convert >/dev/null || { echo "render_check: ImageMagick 'convert' is not installed" >&2; exit 2; }

declare -A SHARP SPREAD
fail=0
for p in $PRESETS; do
	img="$OUT/$p.png"
	rm -f "$img"
	echo "render_check: taking the $p screenshot..."
	"$ROOT/tools/dev/gd.sh" shot "$img" --delay=3 --quality="$p" >"$OUT/$p.log" 2>&1
	if [ ! -s "$img" ]; then
		echo "FAIL [$p]: no screenshot was written (see $OUT/$p.log)"
		fail=1
		continue
	fi
	SHARP[$p]="$(convert "$img" -crop "$CROP" +repage -colorspace Gray -edge 1 -format '%[fx:mean*100]' info:)"
	SPREAD[$p]="$(convert "$img" -colorspace Gray -format '%[fx:standard_deviation*100]' info:)"
	printf 'render_check: %-7s sharpness %6.2f   contrast %5.1f   (%s)\n' "$p" "${SHARP[$p]}" "${SPREAD[$p]}" "$img"
done

# The median of the sharpness values is what "the others" are compared with.
median="$(for p in "${!SHARP[@]}"; do echo "${SHARP[$p]}"; done | sort -g | awk '{a[NR]=$1} END {if (NR==0) print 0; else if (NR%2) print a[(NR+1)/2]; else print (a[NR/2]+a[NR/2+1])/2}')"

for p in "${!SHARP[@]}"; do
	s="${SHARP[$p]}"
	if awk -v s="${SPREAD[$p]}" -v m="$MIN_SPREAD" 'BEGIN {exit !(s < m)}'; then
		echo "FAIL [$p]: the picture is nearly a single colour (contrast ${SPREAD[$p]}, need $MIN_SPREAD): a black or blank screen? $OUT/$p.png"
		fail=1
	fi
	if awk -v s="$s" -v m="$MIN_SHARP" 'BEGIN {exit !(s < m)}'; then
		echo "FAIL [$p]: out of focus. Sharpness $s is below $MIN_SHARP; everything is blurred, even at the focus distance. $OUT/$p.png"
		fail=1
	elif [ "${#SHARP[@]}" -gt 2 ] && awk -v s="$s" -v m="$median" -v r="$MIN_RATIO" 'BEGIN {exit !(s < m * r)}'; then
		echo "FAIL [$p]: much softer than the other presets (sharpness $s, median $median, allowed down to $(awk -v m="$median" -v r="$MIN_RATIO" 'BEGIN {printf "%.2f", m * r}')). $OUT/$p.png"
		fail=1
	fi
done

# One busy service picture of each place at High (V2): each must be in focus
# and far from one flat colour (no empty sky, no black or blank screen).
PLACES="${PLACES:-main_street express orbital}"
for pl in $PLACES; do
	img="$OUT/place_$pl.png"
	rm -f "$img"
	echo "render_check: taking the $pl screenshot..."
	"$ROOT/tools/dev/gd.sh" shot "$img" --delay=3 --quality=high --location="$pl" --scenario=service --players=2 >"$OUT/place_$pl.log" 2>&1
	if [ ! -s "$img" ]; then
		echo "FAIL [$pl]: no screenshot was written (see $OUT/place_$pl.log)"
		fail=1
		continue
	fi
	s="$(convert "$img" -crop "$CROP" +repage -colorspace Gray -edge 1 -format '%[fx:mean*100]' info:)"
	sp="$(convert "$img" -colorspace Gray -format '%[fx:standard_deviation*100]' info:)"
	printf 'render_check: %-11s sharpness %6.2f   contrast %5.1f   (%s)\n' "$pl" "$s" "$sp" "$img"
	if awk -v s="$sp" -v m="$MIN_SPREAD" 'BEGIN {exit !(s < m)}'; then
		echo "FAIL [$pl]: the picture is nearly a single colour (contrast $sp, need $MIN_SPREAD). $img"
		fail=1
	fi
	if awk -v s="$s" -v m="$MIN_SHARP" 'BEGIN {exit !(s < m)}'; then
		echo "FAIL [$pl]: out of focus (sharpness $s, need $MIN_SHARP). $img"
		fail=1
	fi
done

if [ "$fail" = 0 ]; then
	echo "render_check: PASS (${#SHARP[@]} presets sharp, median sharpness $median; places: $PLACES)"
else
	echo "render_check: FAILED"
fi
exit $fail
