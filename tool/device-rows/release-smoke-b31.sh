#!/usr/bin/env bash
# 0.3.1's release pass, part B, kind=prod-release (the store's flavour,
# release, R8, the same source as the AAB). release-smoke-b.sh's children
# unchanged, plus backup v2 on the release build:
#   tips-lang    pig tips offered in English only (with the English control)
#   pr87         the backup rows BK-1..9 and BK-4c (BK-1/BK-2: the build's own
#                v2 round trip; BK-3: the wrong password)
#   group-231r   RV-4 9 characters refused, RV-1 the v2 header, RV-2 Node opens
#                the release build's own file (C-B1(b))
# Back up's time (T-B) and the v1/v2 fixture restores (T-R1: an 8-character
# v1 file; T-R: a v2 file sealed outside the build) run in part C-new
# (release-smoke-c31n.sh, group-231t).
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
  echo "$(stamp) RELEASE PASS B (0.3.1): ${RESULTS[*]}"
  for r in "${RESULTS[@]}"; do [ "${r#*=}" = 0 ] || exit 1; done
}
trap finish EXIT
child tips-lang
child pr87
child group-231r
