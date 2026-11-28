#!/usr/bin/env bash
# The store's build with backup on, on master after the landing: one
# prod-release run for two scripts, each unchanged, as a child:
#   r1-net-backup.sh  R1: the app's own network bytes 0 before and after a
#                     session with a backup and Restore's screen, with the
#                     positive control; FIRST, so its "before" reading is
#                     taken on the fresh install, before any launch
#   pr87.sh           the backup rows (BK-1..9, BK-4c) on the store's build
#                     (root reads: run-as doesn't work on a release build)
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "$KIND" = prod-release ] || { echo "$(stamp) STOP: dispatch with kind=prod-release (kind is $KIND)"; exit 7; }
RESULTS=()
child(){ # child <script>: one script's rows, its exit kept
  local s=$1 rc=0
  echo "$(stamp) ===== $s ====="
  bash "$HERE/$s.sh" || rc=$?
  RESULTS+=("$s=$rc")
  echo "$(stamp) ===== $s: exit $rc ====="
}
finish(){
  echo "$(stamp) R1 WITH BACKUP + BACKUP ROWS (store build): ${RESULTS[*]}"
  for r in "${RESULTS[@]}"; do [ "${r#*=}" = 0 ] || exit 1; done
}
trap finish EXIT
child r1-net-backup
child pr87
