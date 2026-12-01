#!/bin/bash
# Matrix runner for quartzcore-metal-zero-copy.m: zero-copy OFF/ON x the Vulkan+GL stacks given in ZC_STACKS
# (names the guest launcher understands, default "lvp asahi") x scenarios, the fallback triggers and the negative controls.
#
#   ZC_TEST_BIN=path/to/built/quartzcore-metal-zero-copy ZC_GUEST_RUN=path/to/launcher quartzcore-metal-zero-copy.sh [stack...]
#
# The launcher is called as `ICD=<stack> GUEST_ENV="VAR=value ..." launcher BINARY ARGS...` and must run the guest
# binary and print its output (the Darling prefix, display and Vulkan ICD are its business). Prints one line per row
# with the scenario's own verdict, and the state of the zero-copy path it ended in. Exit status is 1 when a row failed.
set -u
BIN=${ZC_TEST_BIN:?set ZC_TEST_BIN}
RUN=${ZC_GUEST_RUN:?set ZC_GUEST_RUN}
STACKS=${*:-${ZC_STACKS:-"lvp asahi"}}
SCENARIOS=${ZC_SCENARIOS:-"basic resize pool sync formats sizes mixed gl gl-import leaks resizeleak layers16 hidden inflight failresize alpha"}
fails=0
LOG=${ZC_LOG_DIR:-/tmp}/zc-matrix.$$
mkdir -p "$LOG"

row() { # stack flag label expect envextra scenario [wantfail]
	local stack=$1 flag=$2 label=$3 expect=$4 extra=$5 scenario=$6 wantfail=${7:-0}
	local env="ZC_EXPECT=$expect $extra"
	[ "$flag" = on ] && env="DARLING_METAL_ZERO_COPY=1 $env"
	local out=$LOG/$stack-$flag-$label.log
	ICD=$stack GUEST_ENV="$env" "$RUN" "$BIN" "$scenario" > "$out" 2>&1
	local last status state lines
	last=$(grep -E '^(PASS|FAIL|SKIP)' "$out" | tail -1)
	state=$(grep -E '^STATE ' "$out" | tail -1 | sed 's/^STATE [a-z-]* //; s/ modifier=.*selftest=/ selftest=/; s/ reason=.*/ reason=.../')
	status=${last:-"FAIL (no verdict)"}
	lines=$(grep -c 'zero-copy DMA-BUF path disabled' "$out")
	# a stack whose EGL cannot import dma-bufs (or whose GL cannot do what the path needs) turns the path off at the first drawable
	# with a reason that says so: a row that expects the path active is skipped there, not failed
	if [ "$expect" = active ] && echo "$state" | grep -q 'zero-copy=fallback' && grep -qE 'disabled for this process: (EGL lacks|the host.s libEGL|no EGL display|EGL imports no|every modifier EGL|EGL advertises|the Metal device)' "$out"; then
		reason=$(grep -o 'disabled for this process: [^;]*' "$out" | head -1)
		printf '%-7s %-3s %-26s SKIP: %s\n' "$stack" "$flag" "$label" "$reason"
		return
	fi
	if [ "$wantfail" = 1 ]; then
		case $status in FAIL*) status="PASS (negative control: the test failed as it must)";; *) status="FAIL (negative control: the test did not notice)";; esac
	fi
	printf '%-7s %-3s %-26s %-60s | %s | disable-log-lines=%s\n' "$stack" "$flag" "$label" "$status" "${state:-no state}" "$lines"
	case $status in FAIL*) fails=$((fails + 1));; esac
	echo "$out"> /dev/null
}

for stack in $STACKS; do
	for flag in off on; do
		for sc in $SCENARIOS; do
			expect=off
			if [ "$flag" = on ]; then
				case $sc in sizes|gl|gl-import|leaks|mixed) expect=any;; *) expect=active;; esac
			else
				case $sc in gl|gl-import) expect=any;; esac
			fi
			extra=""
			[ "$sc" = sync ] && extra="ZC_BUSY=${ZC_SYNC_BUSY:-400}"
			row "$stack" "$flag" "$sc" "$expect" "$extra" "$sc"
		done
	done
	# each fallback trigger: one log line, the CPU path takes over, frames keep presenting
	for kind in alloc import selftest copy framecopy sync; do
		row "$stack" on "fallback-$kind" fallback "DARLING_METAL_ZERO_COPY_TEST_FAIL=$kind" basic
		lines=$(grep -c 'zero-copy DMA-BUF path disabled' "$LOG/$stack-on-fallback-$kind.log")
		if [ "$lines" != 1 ]; then echo "FAIL fallback-$kind logged $lines disable lines, not 1"; fails=$((fails + 1)); fi
	done
	# the stress scenarios with a failing step: every layer falls back, once, and keeps presenting
	for kind in framecopy sync; do
		for sc in layers16 failresize; do
			row "$stack" on "fallback-$sc-$kind" fallback "DARLING_METAL_ZERO_COPY_TEST_FAIL=$kind" "$sc"
			lines=$(grep -c 'zero-copy DMA-BUF path disabled' "$LOG/$stack-on-fallback-$sc-$kind.log")
			if [ "$lines" != 1 ]; then echo "FAIL fallback-$sc-$kind logged $lines disable lines, not 1"; fails=$((fails + 1)); fi
		done
	done
	# the path turned off between the two questions of a new drawable (QuartzCore #1156): one log line, the CPU path takes over
	row "$stack" on "fallback-probegap" fallback "DARLING_METAL_ZERO_COPY_TEST_FAIL_BETWEEN_PROBES=1" probegap
	lines=$(grep -c 'zero-copy DMA-BUF path disabled' "$LOG/$stack-on-fallback-probegap.log")
	if ! grep -q 'between the two probes' "$LOG/$stack-on-fallback-probegap.log"; then
		echo "SKIP $stack fallback-probegap: the path was unavailable before a drawable asked about it, nothing was injected (the row above proves nothing)"
	elif [ "$lines" != 1 ]; then echo "FAIL fallback-probegap logged $lines disable lines, not 1"; fails=$((fails + 1)); fi
	# negative controls: a path that is broken on purpose must be noticed
	row "$stack" on "negctl-skip-wait" active "DARLING_METAL_ZERO_COPY_TEST_SKIP_WAIT=1 ZC_BUSY=${ZC_SYNC_BUSY:-400}" sync 1
	row "$stack" on "negctl-fourcc-selftest" fallback "DARLING_METAL_ZERO_COPY_TEST_FOURCC_SWAP=1" basic
	row "$stack" on "negctl-fourcc-noselftest" active "DARLING_METAL_ZERO_COPY_TEST_FOURCC_SWAP=1 DARLING_METAL_ZERO_COPY_TEST_SKIP_SELFTEST=1" basic 1
	row "$stack" on "negctl-alpha-fourcc" active "DARLING_METAL_ZERO_COPY_TEST_FOURCC_SWAP=1 DARLING_METAL_ZERO_COPY_TEST_SKIP_SELFTEST=1" alpha 1
	# informational throughput
	for flag in off on; do
		for size in 1280x720 1920x1080 3840x2160; do
			env="ZC_EXPECT=any ZC_PERF_SIZE=$size"
			[ "$flag" = on ] && env="DARLING_METAL_ZERO_COPY=1 $env"
			ICD=$stack GUEST_ENV="$env" "$RUN" "$BIN" perf 2>&1 | grep '^PERF' | sed "s/^/$stack $flag /"
		done
	done
done
echo "logs: $LOG"
[ "$fails" = 0 ] && echo "ALL ROWS PASS" || echo "$fails ROW(S) FAILED"
exit $((fails ? 1 : 0))
