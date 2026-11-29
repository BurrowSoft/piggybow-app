#!/usr/bin/env bash
# The 0.2.0 release smoke, part B (two runs, as one won't fit the job's
# 60 minutes), on the final 0.2.0 master, kind=prod-release: the store's
# flavour, release, R8, the same source as the AAB. Each child unchanged:
#   pig tips offered in English only (with the English control), then the backup rows BK-1..9 and BK-4c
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
  echo "$(stamp) RELEASE SMOKE B: ${RESULTS[*]}"
  for r in "${RESULTS[@]}"; do [ "${r#*=}" = 0 ] || exit 1; done
}
trap finish EXIT
child tips-lang
child pr87
