#!/usr/bin/env bash
# #137 (receipt photos: the store, its deletes and the backup rules; no UI
# yet), kind=debug (staging, run-as), zone UTC. Each child unchanged:
#   group-137ps     PS-1..3: the photo folder, the start's sweep, Delete everything
#   group-137flows  flows 10 and 76: delete with Undo, Add again
#   pr87            the backup file's rows BK-1..9 (a restore replaces the journal)
. "$(dirname "$0")/lib.sh"
guard_emulator
RESULTS=()
child(){ # child <script>: one script's rows, its exit kept
  local s=$1 rc=0
  echo "$(stamp) ===== $s ====="
  bash "$HERE/$s.sh" || rc=$?
  RESULTS+=("$s=$rc")
  echo "$(stamp) ===== $s: exit $rc ====="
}
finish(){
  echo "$(stamp) GROUP 137: ${RESULTS[*]}"
  for r in "${RESULTS[@]}"; do [ "${r#*=}" = 0 ] || exit 1; done
}
trap finish EXIT
child group-137ps
child group-137flows
child pr87
