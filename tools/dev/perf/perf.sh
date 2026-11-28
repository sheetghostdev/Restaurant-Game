#!/bin/bash
# Performance harness driver (package Q1). Runs tools/dev/perf/perf_runner
# scenarios headless (or rendered with the software renderer), repeats them
# and prints a summary with the spread between runs. docs/dev/PERFORMANCE.md
# explains the numbers.
#
#   tools/dev/perf/perf.sh run <scenario> [runs] [runner args...]
#       headless; prints each run's PERF line and a summary (mean of the runs'
#       means, the spread, median p95/p99). JSON per run in $PERF_OUT.
#   tools/dev/perf/perf.sh render <scenario> <quality> [runner args...]
#       one rendered run (xvfb + lavapipe): adds draw calls and primitives.
#   tools/dev/perf/perf.sh net [runs] [runner args...]
#       a host and a client process (4 players); both report.
#   tools/dev/perf/perf.sh loading [--no-loading] [--quality=P] [--shot=card.png]
#       rendered: the loading card's length and longest frame, then the
#       first-appearance hitches in play (fire, a new dish, new guests).
#   tools/dev/perf/perf.sh days [N]
#       N whole days with the soak bots: nodes, orphans, objects, memory per day.
#   tools/dev/perf/perf.sh all [runs]
#       the headless scenarios street, rush, train, station and net.
#
# Scenarios: street rush train station (see perf_runner.gd). Useful runner
# args: --seconds=S --warm=S --fps=N --slow=MS --probe --attribute.
# This machine is shared and has no GPU: compare before/after on the same
# scenario, never absolute milliseconds against another machine.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$ROOT"
GDSH="$ROOT/tools/dev/gd.sh"
OUT="${PERF_OUT:-$ROOT/.godot/xdg/perf}"
mkdir -p "$OUT"
TMO="${TMO:-600}"
SCENE="res://tools/dev/perf/perf_runner.tscn"

summary() {
	# $@: json files
	python3 - "$@" <<'EOF'
import json, sys, statistics as st
rows = []
for p in sys.argv[1:]:
    try:
        rows.append(json.load(open(p)))
    except Exception as e:
        print("  (unreadable %s: %s)" % (p, e))
if not rows:
    sys.exit(1)
def col(k, s):
    return [r[k][s] for r in rows if k in r]
for name in sorted(set(r["scenario"] for r in rows)):
    rs = [r for r in rows if r["scenario"] == name]
    m = [r["busy_ms"]["mean"] for r in rs]
    p95 = [r["busy_ms"]["p95"] for r in rs]
    p99 = [r["busy_ms"]["p99"] for r in rs]
    ph = [r["physics_ms"]["mean"] for r in rs]
    pr = [r["process_ms"]["mean"] for r in rs]
    print("SUMMARY %-14s runs=%d  mean %.2f ms (spread %.2f-%.2f)  p95 %.2f  p99 %.2f (spread %.2f-%.2f)  physics %.2f  process %.2f  nodes %d  objects %d  mem %.0f MB" % (
        name, len(rs), st.mean(m), min(m), max(m), st.median(p95), st.median(p99), min(p99), max(p99), st.mean(ph), st.mean(pr),
        st.median([r["nodes"] for r in rs]), st.median([r["objects"] for r in rs]), st.median([r["memory_mb"] for r in rs])))
    cpu = [r.get("cpu_ms_per_frame", -1) for r in rs if r.get("cpu_ms_per_frame", -1) >= 0]
    if cpu:
        print("        process CPU time %.2f ms per frame (spread %.2f-%.2f): what the frame costs with the machine to itself" % (st.mean(cpu), min(cpu), max(cpu)))
    if "draw_calls" in rs[0]:
        print("        draw calls %d  primitives %d  (quality %s)" % (st.median([r["draw_calls"] for r in rs]), st.median([r["primitives"] for r in rs]), rs[0]["quality"]))
    if "probe_ms_per_frame" in rs[0]:
        keys = sorted(rs[0]["probe_ms_per_frame"], key=lambda k: -rs[0]["probe_ms_per_frame"][k])
        print("        probes (ms/frame): " + ", ".join("%s %.3f" % (k, st.median([r["probe_ms_per_frame"].get(k, 0) for r in rs])) for k in keys[:14]))
    if rs[0].get("counts_per_s"):
        print("        events/s: " + ", ".join("%s %.1f" % (k, st.median([r["counts_per_s"].get(k, 0) for r in rs])) for k in sorted(rs[0]["counts_per_s"])))
    if "attribute" in rs[0]:
        a = rs[0]["attribute"]
        keys = sorted(a, key=lambda k: -a[k]["ms_per_frame"])
        print("        by script (ms/frame, calls): " + ", ".join("%s %.3f/%d" % (k, st.median([r["attribute"].get(k, {"ms_per_frame": 0})["ms_per_frame"] for r in rs]), a[k]["calls_per_frame"]) for k in keys[:18]))
    if "net_bytes_per_s" in rs[0]:
        print("        net bytes/s sent %.0f received %.0f" % (st.median([r["net_bytes_per_s"]["sent"] for r in rs]), st.median([r["net_bytes_per_s"]["received"] for r in rs])))
EOF
}

run_one() {
	# $1 scenario, $2 json, rest: runner args
	local sc="$1" js="$2"; shift 2
	timeout "$TMO" "$GDSH" run "$SCENE" -- "--scenario=$sc" "--json=$js" "$@" 2>&1 | grep -E "^PERF|SCRIPT ERROR|ERROR:" | head -20
}

cmd="${1:-help}"; shift || true
case "$cmd" in
	run)
		sc="${1:?scenario}"; shift
		runs="${1:-3}"; [[ "$runs" =~ ^[0-9]+$ ]] && shift || runs=3
		"$GDSH" import
		files=()
		for ((i = 1; i <= runs; i++)); do
			js="$OUT/${sc}_${i}.json"; rm -f "$js"
			run_one "$sc" "$js" "--seed=$i" "$@"
			[ -s "$js" ] && files+=("$js")
		done
		[ "${#files[@]}" -gt 0 ] && summary "${files[@]}" ;;
	render)
		sc="${1:?scenario}"; q="${2:?quality}"; shift 2
		"$GDSH" import
		js="$OUT/${sc}_render_${q}.json"; rm -f "$js"
		icd=/opt/lavapipe/lvp_icd.json
		[ -f "$icd" ] && export VK_ICD_FILENAMES="$icd"
		export XDG_DATA_HOME="$ROOT/.godot/xdg/data" XDG_CONFIG_HOME="$ROOT/.godot/xdg/config" XDG_CACHE_HOME="$ROOT/.godot/xdg/cache"
		GD="${GODOT:-${MISE_TOOLS:-$HOME/.cache/mise-tools}/Godot_v4.7.2-stable_linux.x86_64}"
		timeout "${TMO:-900}" xvfb-run -a -s "-screen 0 1600x900x24" "$GD" --path . --resolution 1600x900 "$SCENE" -- "--scenario=$sc" "--quality=$q" "--json=$js" --fps=0 --warm=6 --seconds=8 "$@" 2>&1 | grep -E "^PERF|SCRIPT ERROR" | head
		[ -s "$js" ] && summary "$js" ;;
	net)
		runs="${1:-1}"; [[ "$runs" =~ ^[0-9]+$ ]] && shift || runs=1
		"$GDSH" import
		export XDG_DATA_HOME="$ROOT/.godot/xdg/data" XDG_CONFIG_HOME="$ROOT/.godot/xdg/config" XDG_CACHE_HOME="$ROOT/.godot/xdg/cache"
		export MISE_PORT="${MISE_PORT:-$((24700 + $(printf '%s' "$ROOT" | cksum | cut -d' ' -f1) % 200))}"
		GD="${GODOT:-${MISE_TOOLS:-$HOME/.cache/mise-tools}/Godot_v4.7.2-stable_linux.x86_64}"
		files=()
		for ((i = 1; i <= runs; i++)); do
			hj="$OUT/net_host_$i.json"; cj="$OUT/net_client_$i.json"; rm -f "$hj" "$cj"
			timeout "$TMO" "$GD" --headless --path . "$SCENE" -- --scenario=net --net-host "--json=$hj" --warm=10 "$@" >"$OUT/net_host_$i.log" 2>&1 &
			hp=$!
			sleep 1
			timeout "$TMO" "$GD" --headless --path . "$SCENE" -- --scenario=net --net-client "--json=$cj" --warm=6 "$@" >"$OUT/net_client_$i.log" 2>&1
			wait $hp
			grep -h -E "^PERF|SCRIPT ERROR" "$OUT/net_host_$i.log" "$OUT/net_client_$i.log" | head
			[ -s "$hj" ] && files+=("$hj")
			[ -s "$cj" ] && files+=("$cj")
		done
		[ "${#files[@]}" -gt 0 ] && summary "${files[@]}" ;;
	loading)
		"$GDSH" import
		icd=/opt/lavapipe/lvp_icd.json
		[ -f "$icd" ] && export VK_ICD_FILENAMES="$icd"
		export XDG_DATA_HOME="$ROOT/.godot/xdg/data" XDG_CONFIG_HOME="$ROOT/.godot/xdg/config" XDG_CACHE_HOME="$ROOT/.godot/xdg/cache"
		GD="${GODOT:-${MISE_TOOLS:-$HOME/.cache/mise-tools}/Godot_v4.7.2-stable_linux.x86_64}"
		timeout "${TMO:-900}" xvfb-run -a -s "-screen 0 1600x900x24" "$GD" --path . --resolution 1600x900 res://tools/dev/perf/loading_probe.tscn -- "$@" 2>&1 | grep -E "^LOAD|^saved|SCRIPT ERROR" ;;
	days)
		n="${1:-10}"
		"$GDSH" import
		TMO="${TMO:-3000}" timeout "${TMO:-3000}" "$GDSH" run "$SCENE" -- --scenario=days "--days=$n" "--json=$OUT/days.json" --fps=0 2>&1 | grep -E "^PERF|SCRIPT ERROR" ;;
	all)
		runs="${1:-3}"
		for sc in street rush train station; do "$0" run "$sc" "$runs" | grep -E "^SUMMARY|SCRIPT ERROR"; done
		"$0" net 1 | grep -E "^SUMMARY|SCRIPT ERROR" ;;
	*) sed -n 2,24p "$0" ;;
esac
