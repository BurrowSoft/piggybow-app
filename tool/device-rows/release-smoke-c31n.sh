#!/usr/bin/env bash
# 0.3.1's release pass, part C's new rows (a job of their own beside
# release-smoke-c.sh's 0.3.0 rows, for the 60-minute job), kind=prod-release:
# the store's flavour, release, R8, the same source as the AAB. No run-as. Each
# child unchanged:
#   C-K1 group-227c  the keyboard focus ring: KR-1/1t (an Add sheet tile), KR-5/5t (the tab bar)
#   C-K2 group-235   a PIN typed: K-1..K-3 (digits, Backspace/Delete, Enter unlocks), K-4 touch
#   C-S1 group-228c  the launch screen: SB1, SB2 x3
#   C-B1 group-231t  backup v2's native key: T-B (Back up's time, the share sheet probe),
#                    T-R (a v2 file sealed outside the build, its sha256 in the row), T-R1 (a v1 file)
# C-B1's round trip on the build itself comes from part B's backup rows.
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
  echo "$(stamp) RELEASE PASS C (new rows): ${RESULTS[*]}"
  for r in "${RESULTS[@]}"; do [ "${r#*=}" = 0 ] || exit 1; done
}
trap finish EXIT
child group-227c
child group-235
child group-228c
child group-231t
