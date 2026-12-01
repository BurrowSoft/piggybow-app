#!/usr/bin/env bash
# #79 (iPhone first) on Android, its post-merge head, kind=release (the
# staging flavour, release, R8): the backup rows BK-1..9 and BK-4c, then the
# launch, the journal loop and the lock. Each child unchanged.
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "$KIND" = release ] || { echo "$(stamp) STOP: dispatch with kind=release (kind is $KIND)"; exit 7; }
RESULTS=()
child(){ # child <script>: one script's rows, its exit kept
  local s=$1 rc=0
  echo "$(stamp) ===== $s ====="
  bash "$HERE/$s.sh" || rc=$?
  RESULTS+=("$s=$rc")
  echo "$(stamp) ===== $s: exit $rc ====="
}
finish(){
  echo "$(stamp) GROUP 79: ${RESULTS[*]}"
  for r in "${RESULTS[@]}"; do [ "${r#*=}" = 0 ] || exit 1; done
}
trap finish EXIT
child pr87
child group-79flows
