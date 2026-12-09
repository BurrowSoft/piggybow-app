#!/usr/bin/env bash
# F-TIPS-OFF-1: pig tips turned on in English, then the app in German. Master
# hides Me's Pig tips row wherever tips aren't offered, so Off can't be reached;
# the fix keeps the row while tips are on, saying why no tip comes.
# kind=tips-mock (AI_TIPS_ENABLED, this runner's mock tips server), zone UTC,
# upgrade_from = master before the fix: the rows start on master's APK and the
# head's goes on over it in place (install -r, the same data and language).
#   TO-0  control, master's APK: tips on in en (94b), the app → de, a cold start:
#         no Pig tips row anywhere on Me (94f) - the bug, shown on this job's device
#   TO-1  the head's APK over it, still in de: Me's row is there, on, with
#         "Pausiert, solange die App nicht auf Englisch ist." (tf_paused)
#   TO-2  tapping it: off at once (no consent sheet), the off note, the row goes
#         (tf_off); after a cold start in de, still no row (94f)
#   TO-3  back in en: Me's row is there and off ("Off. Home shows your pig's
#         built-in tips."), Home's idea isn't the AI one (tf_en_off); tips turn
#         on again from Me through the consent sheet, with a new signup at the
#         mock (tf_en_on; no new tip the same day, by design: TI-7b)
# The mock's requests are kept (tips-mock.jsonl); the forget calls around TO-2
# are logged, not asserted.
. "$(dirname "$0")/lib.sh"
guard_emulator
[ "${KIND:-}" = tips-mock ] || { echo "STOP: kind '${KIND:-?}': these rows need kind=tips-mock (the mock tips server), never a real one"; exit 1; }
[ -n "${UPGRADE_APK:-}" ] || { echo "STOP: dispatch with upgrade_from = master before the fix (TO-0 runs on its APK)"; exit 1; }
HERE=$(dirname "$0")
LOG="$OUT/tips-mock.jsonl"
python3 "$HERE/tips_mock.py" 8787 "$LOG" "$HERE/pig-tip-request.json" &
MOCK=$!
cleanup(){ RC=$?
  kill "$MOCK" 2>/dev/null
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) the mock's log: $(wc -l < "$LOG" 2>/dev/null) requests (kept as evidence: tips-mock.jsonl)"
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 4   # TO-0..TO-3
}
trap cleanup EXIT
install_verify || exit $?
TIP="(Try one no-spend day|Look back at what felt worth it|Put a small amount toward your goal)"   # any of the mock's three
lang(){ A shell cmd locale set-app-locales "$P" --locales "$1" >/dev/null 2>&1; echo "$(stamp) app language: $(A shell cmd locale get-app-locales "$P" 2>/dev/null | tr -d '\r')"; }
n_path(){ jq -s --arg p "$1" '[.[] | select(.path == $p)] | length' "$LOG" 2>/dev/null || echo "?"; }
FORGET=/functions/v1/pig-tip/forget

# TO-0, master's APK
lang en-US
S0=$(n_path /auth/v1/signup)
if MF_NAME=to0-fresh mf flows/pb1/wp_fresh_me.yaml && MF_NAME=to0-tips mf flows/pb1/94b_tips_yes.yaml -e "TIP=$TIP" \
   && [ "$(n_path /auth/v1/signup)" -gt "$S0" ]; then
  lang de-DE
  if MF_NAME=to0-de mf flows/pb1/94f_tips_not_offered.yaml -e ME_TAB=Ich -e LANG_TAG=de-master; then
    row TO-0 PASS "master's APK: tips on in en (a signup and a written tip from the mock), then the app in German: no Pig tips row anywhere on Me, so Off can't be reached (shot 94f-me-de-master)"
  else
    row TO-0 FAIL "master's APK in German: flow 94f (the row was there, or the app wasn't in German; the step is in its log): the control doesn't show the bug"
  fi
else
  row TO-0 FAIL "master's APK: tips didn't turn on in en (flows wp_fresh_me, 94b, or no signup at the mock)"
  row TO-1 FAIL "not reached"; row TO-2 FAIL "not reached"; row TO-3 FAIL "not reached"; exit 1
fi

# TO-1, the head's APK in place
if ! upgrade_to_head; then
  row TO-1 FAIL "the head's APK didn't go on in place (the same uid, byte-equal)"; row TO-2 FAIL "not reached"; row TO-3 FAIL "not reached"; exit 1
fi
if MF_NAME=to1 mf flows/pb1/tf_paused.yaml; then
  row TO-1 PASS "the head's APK over master's (same data, still German): Me's row is there, on, 'Pausiert, solange die App nicht auf Englisch ist.' (shot tf-paused)"
else
  row TO-1 FAIL "flow tf_paused (the step is in its log)"; row TO-2 FAIL "not reached"; row TO-3 FAIL "not reached"; exit 1
fi

# TO-2
F0=$(n_path "$FORGET")
if MF_NAME=to2 mf flows/pb1/tf_off.yaml && MF_NAME=to2-cold mf flows/pb1/94f_tips_not_offered.yaml -e ME_TAB=Ich -e LANG_TAG=de-off; then
  row TO-2 PASS "tapped in German: off at once, no consent sheet, 'Schweinchen-Tipps sind aus.', the row gone (shot tf-off); after a cold start in German still no row (shot 94f-me-de-off); forget calls at the mock: $F0 -> $(n_path "$FORGET")"
else
  row TO-2 FAIL "flow tf_off or the cold start's 94f (the step is in its log); forget calls $F0 -> $(n_path "$FORGET")"
fi

# TO-3
lang en-US
S3=$(n_path /auth/v1/signup)
if MF_NAME=to3-cold mf flows/pb1/wp_keep_me.yaml && MF_NAME=to3 mf flows/pb1/tf_en_off.yaml \
   && MF_NAME=to3-on mf flows/pb1/tf_en_on.yaml && [ "$(n_path /auth/v1/signup)" -gt "$S3" ]; then
  row TO-3 PASS "back in English: Me's row is there and off, Home's idea not the AI one (shot tf-en-off); on again from Me through the consent sheet, 'On: one idea a day…', a new signup at the mock ($S3 -> $(n_path /auth/v1/signup)) (shot tf-en-on). No new tip the same day, by design (TI-7b)"
else
  row TO-3 FAIL "back in English: flows wp_keep_me, tf_en_off or tf_en_on (the step is in its log), or no new signup ($S3 -> $(n_path /auth/v1/signup))"
fi
