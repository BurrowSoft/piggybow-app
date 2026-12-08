#!/usr/bin/env bash
# The CI emulator step's end (.github/workflows/emulator.yaml), right after
# run.sh, whatever run.sh returned; never run on a PC. The emulator action's
# own shutdown sends "emu kill" and then waits, with no bound, for the
# emulator's processes to exit: once its qemu stayed up and the job ran into
# its time limit, cancelled, with no evidence uploaded. So this stops it
# first, within a bound: "emu kill", up to $STOP_WAIT seconds (default 30)
# for every process whose program is under $ANDROID_HOME/emulator/ (qemu,
# netsimd, crashpad_handler) to exit, then SIGKILL to those still up, by
# PID. The action's own "emu kill" then finds no device, which it only
# logs. It always exits 0: the step's result stays run.sh's.
set -uo pipefail
SERIAL=${SERIAL:-emulator-5554}
WAIT=${STOP_WAIT:-30}
case "$SERIAL" in
  emulator-*) ;;
  *) echo "REFUSING: '$SERIAL' is not an emulator serial"; exit 0 ;;
esac
case "$WAIT" in
  '' | *[!0-9]*) WAIT=30 ;;
esac
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
root=""
[ -n "$sdk" ] && root=$(cd "$sdk/emulator" 2>/dev/null && pwd -P)

# The PIDs whose program file is under $root: the emulator's own, nothing
# else on the runner.
mine() {
  [ -n "$root" ] || return 0
  local p exe
  for p in /proc/[0-9]*; do
    exe=$(readlink "$p/exe" 2>/dev/null) || continue
    case "$exe" in "$root"/*) echo "${p#/proc/}" ;; esac
  done
}

adb -s "$SERIAL" emu kill 2>&1 || true
if [ -z "$root" ]; then
  echo "::warning::no \$ANDROID_HOME/emulator: sent emu kill only"
  exit 0
fi
for _ in $(seq 1 "$WAIT"); do
  if [ -z "$(mine)" ]; then echo "emulator stopped"; exit 0; fi
  sleep 1
done
left=$(mine)
if [ -z "$left" ]; then echo "emulator stopped"; exit 0; fi
echo "emulator still up after ${WAIT}s: SIGKILL to $(echo "$left" | wc -l) process(es)"
# shellcheck disable=SC2086 # one PID per word
kill -9 $left 2>/dev/null || true
sleep 1
if [ -z "$(mine)" ]; then
  echo "emulator stopped (killed)"
else
  echo "::warning::emulator processes still up after SIGKILL"
fi
exit 0
