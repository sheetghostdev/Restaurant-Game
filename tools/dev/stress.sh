#!/bin/bash
# Dev helper: run a test suite N times while the CPU is saturated, to find
# tests that only pass on a quiet machine.
#
#   tools/dev/stress.sh <suite> [runs] [burners] [suite args...]
#       suite    a name for `tools/dev/gd.sh test` (e.g. test_runner, places_test)
#       runs     how many times to run it (default 10)
#       burners  busy loops to start (default 4; use 0 for a quiet baseline)
#       suite args  handed to the suite, e.g. --only=hazards for places_test
#
# Every run's full output goes to $STRESS_LOGS (default: .godot/xdg/stress/);
# failing runs keep their log, passing ones are deleted. Prints the result
# line of each run and a summary; exits non-zero if any run failed.
# The busy loops are killed on exit, Ctrl-C and errors (trap), and never
# outlive this script.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUITE="${1:?usage: stress.sh <suite> [runs] [burners]}"
RUNS="${2:-10}"
BURNERS="${3:-4}"
shift 3 2>/dev/null || shift $#
LOGS="${STRESS_LOGS:-$ROOT/.godot/xdg/stress}"
mkdir -p "$LOGS"
PIDS=()
cleanup() {
	local p
	for p in "${PIDS[@]:-}"; do
		[ -n "$p" ] && kill "$p" 2>/dev/null
	done
	wait 2>/dev/null
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

for ((i = 0; i < BURNERS; i++)); do
	( while :; do :; done ) &
	PIDS+=("$!")
done
echo "stress: $SUITE x$RUNS with $BURNERS busy loops (load before: $(cut -d' ' -f1-3 /proc/loadavg))"

# Import once up front so the timed runs do not each re-import.
"$ROOT/tools/dev/gd.sh" import
pass=0
fail=0
for ((n = 1; n <= RUNS; n++)); do
	log="$LOGS/${SUITE}_$(date +%H%M%S)_$n.log"
	start=$SECONDS
	"$ROOT/tools/dev/gd.sh" test "$SUITE" "$@" >"$log" 2>&1
	code=$?
	sum="$(grep -E '^==== ' "$log" | tail -1)"
	errs="$(grep -c 'SCRIPT ERROR' "$log")"
	if [ "$code" = 0 ] && [ "$errs" = 0 ] && [ -n "$sum" ]; then
		pass=$((pass + 1))
		verdict="PASS"
		rm -f "$log"
		extra=""
	else
		fail=$((fail + 1))
		verdict="FAIL"
		extra=" | log $log"
	fi
	printf 'run %2d: %s | %s | script errors: %s | exit %s | %ss%s\n' "$n" "$verdict" "${sum:-no summary line}" "$errs" "$code" "$((SECONDS - start))" "$extra"
done
echo "stress summary: $SUITE: $pass passed, $fail failed of $RUNS (burners=$BURNERS, load after: $(cut -d' ' -f1-3 /proc/loadavg))"
[ "$fail" = 0 ]
