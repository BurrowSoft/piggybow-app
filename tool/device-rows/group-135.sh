#!/usr/bin/env bash
# #135 (F-NS-1: the note chips scroll into view), staging debug: one run for
# two scripts, each unchanged, as a child:
#   group-030sheet.sh    UD-1, NS-1/NS-2 (Maestro input), HP-1/HP-2
#   group-ns2b.sh        NS-2b (#123's follow-up: note suggestions while
#                        editing, typed with real key input)
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "$KIND" = debug ] || { echo "$(stamp) STOP: dispatch with kind=debug (kind is $KIND)"; exit 7; }
RESULTS=()
child(){ # child <script>: one script's rows, its exit kept
  local s=$1 rc=0
  echo "$(stamp) ===== $s ====="
  bash "$HERE/$s.sh" || rc=$?
  RESULTS+=("$s=$rc")
  echo "$(stamp) ===== $s: exit $rc ====="
}
finish(){
  echo "$(stamp) #135 SHEET + NS-2b: ${RESULTS[*]}"
  for r in "${RESULTS[@]}"; do [ "${r#*=}" = 0 ] || exit 1; done
}
trap finish EXIT
child group-030sheet
child group-ns2b
