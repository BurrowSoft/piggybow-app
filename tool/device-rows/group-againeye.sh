#!/usr/bin/env bash
# F-QA-5 (Back up: the same-password-again field gets its own eye,
# backup-again-show). kind=debug, zone UTC, upgrade_from = a master sha
# before it: that APK is AE-0's control, built in the same job.
#   AE-0  master's APK: no backup-again-show; backup-show shows both fields
#         (flow 91g0). Anything else: STOP.
#   AE-1  the head: each eye shows and hides only its own field; each is its
#         own node, labelled "Show / Hide password" and "Show / Hide password
#         again" (flow 91g)
#   AE-2  the head: the first eye as before (flow 91f, #104's BK-9)
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){ RC=$?
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 3   # AE-0..AE-2
}
trap cleanup EXIT

if [ -z "${UPGRADE_APK:-}" ]; then
  echo "$(stamp) no upgrade_from in this run: no master APK for AE-0's control. STOP"
  row AE-0 FAIL "no upgrade_from: the control can't run, so no row does"; exit 1
fi
install_verify || exit $?   # master's APK on (UPGRADE_APK)

if MF_NAME=ae0 mf flows/pb1/91g0_backup_again_control.yaml; then
  row AE-0 PASS "master's APK: no backup-again-show; backup-show showed both passwords (shot 91g0-master-both): the control sees the old behaviour"
else row AE-0 FAIL "control: master didn't show the old behaviour (flow 91g0). STOP, no other row"; exit 1; fi

upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

if MF_NAME=ae1 mf flows/pb1/91g_backup_again_eye.yaml; then
  row AE-1 PASS "flow 91g: backup-show (Show/Hide password) and backup-again-show (Show/Hide password again) are two labelled nodes; again's eye showed only the again field, both together showed both, again's off hid only its own, the first off hid the first (shots 91g-again-shown, 91g-both-shown, 91g-first-shown, 91g-both-hidden)"
else row AE-1 FAIL "flow 91g: see the failing step and its screenshot"; fi

if MF_NAME=ae2 mf flows/pb1/91f_backup_eye.yaml; then
  row AE-2 PASS "flow 91f: the first eye still its own labelled node; it shows and hides the typed password"
else row AE-2 FAIL "flow 91f: the first eye (BK-9) regressed"; fi
