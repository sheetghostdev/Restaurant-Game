#!/bin/bash
# Dev helper: one way to run Godot for checks, tests and screenshots, safe to
# use from several working copies (git worktrees) at the same time.
#
#   tools/dev/gd.sh check                 compile every script
#   tools/dev/gd.sh test <name>           run tests/<name>.tscn headless (e.g. test_runner, save_test)
#   tools/dev/gd.sh test all              every tests/*_test.tscn + test_runner (not net_*, not soak)
#   tools/dev/gd.sh net <name>            host + client processes of tests/<name>.tscn
#   tools/dev/gd.sh soak [args]           tests/soak_test.tscn -- args
#   tools/dev/gd.sh shot <out.png> [args] screenshot via tools/dev/shot_runner.tscn (software Vulkan)
#   tools/dev/gd.sh gallery <out.png> [args]  model gallery screenshot
#   tools/dev/gd.sh seed                  regenerate resources/ from tools/dev/content_seed
#   tools/dev/gd.sh run [godot args]      raw headless Godot in this project
#
# Each working copy gets its own user:// folder (saves, settings) and its own
# network port, so parallel runs never see each other.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
VER="4.7.2-stable"
TOOLS="${MISE_TOOLS:-$HOME/.cache/mise-tools}"
GD="${GODOT:-$TOOLS/Godot_v${VER}_linux.x86_64}"
if [ ! -x "$GD" ]; then
	mkdir -p "$TOOLS"
	echo "gd.sh: downloading Godot $VER..." >&2
	curl -sSL -o "$TOOLS/godot.zip" "https://github.com/godotengine/godot/releases/download/${VER}/Godot_v${VER}_linux.x86_64.zip" \
		&& unzip -q -o "$TOOLS/godot.zip" -d "$TOOLS" && rm -f "$TOOLS/godot.zip"
fi
export XDG_DATA_HOME="$ROOT/.godot/xdg/data"
export XDG_CONFIG_HOME="$ROOT/.godot/xdg/config"
export XDG_CACHE_HOME="$ROOT/.godot/xdg/cache"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
# A stable port per working copy: 24700..24899.
export MISE_PORT="${MISE_PORT:-$((24700 + $(printf '%s' "$ROOT" | cksum | cut -d' ' -f1) % 200))}"
NOISE='ALSA|alsa|audio_driver|All audio drivers|audio_server|^\s*$|Condition "status < 0"|resources still in use|ObjectDB instances were leaked|at: cleanup|at: clear \('

import() { timeout 240 "$GD" --headless --path . --import >/dev/null 2>&1; }
headless() { "$GD" --headless --path . "$@" 2>&1 | grep -v -E "$NOISE"; return "${PIPESTATUS[0]}"; }
rendered() {
	local icd=/opt/lavapipe/lvp_icd.json
	[ -f "$icd" ] && export VK_ICD_FILENAMES="$icd"
	# --win=WxH sizes the virtual screen and the window to match. # hook: V3
	local res=1600x900 a
	for a in "$@"; do case "$a" in --win=*x*) res="${a#--win=}" ;; esac; done   # hook: V3
	timeout "${TMO:-240}" xvfb-run -a -s "-screen 0 ${res}x24" "$GD" --path . --resolution "$res" "$@" 2>&1 | grep -v -E "$NOISE"   # hook: V3
}

cmd="${1:-help}"; shift || true
case "$cmd" in
	import) import ;;
	check)
		import
		timeout 180 "$GD" --headless --path . res://tools/dev/check_all.tscn 2>&1 | grep -E "ERROR|Error|FAILED|Checked|at:" | head -"${LINES_MAX:-60}"
		exit "${PIPESTATUS[0]}" ;;
	test)
		import
		name="${1:?test name or 'all'}"; shift || true
		if [ "$name" = "all" ]; then
			fail=0
			for scn in tests/test_runner.tscn $(ls tests/*_test.tscn | grep -v -E "/(net_|soak_)" | grep -v test_runner); do
				n="$(basename "$scn" .tscn)"
				out="$(timeout "${TMO:-900}" "$GD" --headless --path . "res://$scn" 2>&1)"; code=$?
				sum="$(printf '%s\n' "$out" | grep -E "^==== " | tail -1)"
				errs="$(printf '%s\n' "$out" | grep -c "SCRIPT ERROR")"
				printf '%-22s %s | script errors: %s | exit %s\n' "$n" "${sum:-no summary}" "$errs" "$code"
				if [ "$code" != 0 ] || [ "$errs" != 0 ]; then
					fail=1
					printf '%s\n' "$out" | grep -E "FAIL|SCRIPT ERROR" -A2 | head -30
				fi
			done
			exit $fail
		fi
		TMO="${TMO:-900}"; timeout "$TMO" "$GD" --headless --path . "res://tests/$name.tscn" -- "$@" 2>&1 | grep -v -E "$NOISE"
		exit "${PIPESTATUS[0]}" ;;
	net)
		import
		name="${1:?net test name}"; shift || true
		log="$ROOT/.godot/xdg/$name-host.log"
		timeout 240 "$GD" --headless --path . "res://tests/$name.tscn" -- --net-host "$@" >"$log" 2>&1 &
		hp=$!
		sleep 1
		timeout 240 "$GD" --headless --path . "res://tests/$name.tscn" -- --net-client "$@" 2>&1 | grep -E "CLIENT|FAIL|SCRIPT ERROR"
		code="${PIPESTATUS[0]}"
		wait $hp
		grep -E "HOST|FAIL|SCRIPT ERROR" "$log" | head -20
		exit "$code" ;;
	soak) import; TMO="${TMO:-1200}"; timeout "$TMO" "$GD" --headless --path . res://tests/soak_test.tscn -- "$@" 2>&1 | grep -v -E "$NOISE" ;;
	shot) import; out="${1:?out.png}"; shift; rendered res://tools/dev/shot_runner.tscn -- "--shot=$out" "$@" ;;
	gallery) import; out="${1:?out.png}"; shift; rendered res://tools/dev/model_gallery.tscn -- "--shot=$out" "$@" ;;
	seed) import; headless res://tools/dev/content_seed.tscn; import ;;
	run) headless "$@" ;;
	*) sed -n 2,16p "$0" ;;
esac
