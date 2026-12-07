#!/usr/bin/env bash
# The App lock page (Me → App lock), on the App lock PR's landing head (with
# #241's Change PIN row). kind=debug, zone UTC.
#   AL-1 margins: uiautomator bounds of the switch (me-app-lock), Change PIN
#        (me-lock-change) and the first radio (me-lock-after-immediately):
#        each tile 16 dp (±1) from both screen edges, in dp from `wm density`.
#        That holds only if the PR insets the tiles from outside (the
#        ListView's padding); with the tiles' own contentPadding the id node
#        stays full width (0 dp) on a page that looks right: check which the
#        PR does when it opens, and measure the label's node if needed
#   AL-2 flow alp_back: the page's back arrow, then Android back → Me
#   AL-3 flow alp_radios: each Lock after radio, tapped in turn, the only one
#        selected
#   AL-4 kept and obeyed, with the real clock (AppLock: away >= lockAfter's
#        delay → locked, app_lock.dart:718): 1 minute chosen, kept over a cold
#        start; away 10 s → no lock screen; away 65 s → the lock screen;
#        Immediately chosen; away 2 s → the lock screen
#   AL-5 shots for UX: the page in light and in dark
# The control: master (the page's ListView has no side padding; the tiles'
# contentPadding is zero) fails AL-1 with insets of 0 dp. AL-2..AL-5 pass on
# both.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){ RC=$?
  A shell cmd uimode night no >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 5   # AL-1..AL-5
}
trap cleanup EXIT
install_verify || exit $?
A shell cmd uimode night no >/dev/null 2>&1
DIN="perl $(dirname "$0")/dump_in.pl"
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/alp.xml >/dev/null 2>&1; A pull /sdcard/alp.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/alp.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
resume(){ A shell am start -n "$P/com.burrowsoft.piggybow.MainActivity" >/dev/null 2>&1; sleep 3; }
locked(){ dump "$1" && $DIN "$OUT/$1.xml" lock-screen bounds >/dev/null; }   # 0 when the lock screen is in the dump

# AL-1
if mf flows/pb1/alp_open.yaml && dump al1; then
  DEN=$(A shell wm density | tr -d '\r' | grep -oE '[0-9]+' | tail -1)
  W=$(A shell wm size | tr -d '\r' | grep -oE '[0-9]+x[0-9]+' | tail -1 | cut -dx -f1)
  echo "$(stamp) AL-1: density $DEN, width $W px"
  bad=""; got=""
  for id in me-app-lock me-lock-change me-lock-after-immediately; do
    b=$($DIN "$OUT/al1.xml" "$id" bounds); case "$b" in NOID|NODUMP) bad="$bad $id:$b"; continue;; esac
    set -- $b
    l=$(awk -v p="$1" -v d="$DEN" 'BEGIN { printf "%.1f", p * 160 / d }'); r=$(awk -v p="$3" -v w="$W" -v d="$DEN" 'BEGIN { printf "%.1f", (w - p) * 160 / d }')
    got="$got $id left ${l} dp right ${r} dp;"
    awk -v l="$l" -v r="$r" 'BEGIN { exit !(l >= 15 && l <= 17 && r >= 15 && r <= 17) }' || bad="$bad $id:${l}/${r}dp"
  done
  if [ -z "$bad" ] && [ -n "$DEN" ] && [ -n "$W" ]; then row AL-1 PASS "16 dp (±1) on both sides:$got (dump al1.xml)"
  else row AL-1 FAIL "not 16 dp (±1) on both sides:${bad:- no density/width};$got (dump al1.xml)"; fi
else
  row AL-1 FAIL "flow alp_open, or no dump (the step is in its log)"
fi

# AL-3 (the page is open from AL-1)
if mf flows/pb1/alp_radios.yaml; then row AL-3 PASS "Immediately, then 1 minute, 5 minutes, Immediately: each the only one selected, all three read each time (shot alp-radios)"
else row AL-3 FAIL "flow alp_radios (the step is in its log)"; fi

# AL-2
if mf flows/pb1/alp_back.yaml; then row AL-2 PASS "the back arrow, then Android back: each to Me (the App lock row, the Me tab), the page gone (shot alp-back-arrow)"
else row AL-2 FAIL "flow alp_back (the step is in its log)"; fi

# AL-4. It needs the lock's real clock. At 2ae26a0 that's always so: main.dart
# builds AppLock(...) with no `now:`, so AppLock uses DateTime.now
# (app_lock.dart:308), and fake_now (the journal's Clock) can't reach it;
# fake_now isn't in run.sh's env either, so a check on it would never fire.
# The guard reads the head's own main.dart: an AppLock given a `now:` (which
# could be the pinned clock) → AL-4 refuses, never a misleading verdict.
al4=""
MAIN="${APP_DIR:-$GITHUB_WORKSPACE/app}/lib/main.dart"
if [ ! -f "$MAIN" ]; then al4="no lib/main.dart at $MAIN to check the lock's clock;"
elif perl -0ne 'exit(/AppLock\((?:(?!\)\s*[:;]).){0,600}?\bnow\s*:/s ? 0 : 1)' "$MAIN"; then
  al4="the head's main.dart gives AppLock a now: (maybe the pinned clock), so the real-clock checks can't be judged;"
fi
if [ -n "$al4" ]; then :
elif MF_NAME=alp-pick-1min mf flows/pb1/alp_pick.yaml -e CHOICE=oneMinute; then
  A shell am force-stop "$P"; sleep 1; resume   # a cold start
  if mf flows/pb1/alp_kept.yaml -e CHOICE=oneMinute -e OTHER1=immediately -e OTHER2=fiveMinutes; then
    A shell input keyevent KEYCODE_HOME; sleep 10; resume
    if locked al4-away10; then al4="$al4 1 minute: locked after 10 s away;"; else
      A shell input keyevent KEYCODE_HOME; sleep 65; resume
      if locked al4-away65; then
        if MF_NAME=alp-pick-now mf flows/pb1/alp_pick.yaml -e CHOICE=immediately; then
          A shell input keyevent KEYCODE_HOME; sleep 2; resume
          locked al4-away2 || al4="$al4 Immediately: no lock screen after 2 s away;"
        else al4="$al4 choosing Immediately (flow alp_pick);"; fi
      else al4="$al4 1 minute: no lock screen after 65 s away;"; fi
    fi
  else al4="$al4 1 minute not kept over a cold start (flow alp_kept);"; fi
else al4="$al4 choosing 1 minute (flow alp_pick);"; fi
if [ -z "$al4" ]; then row AL-4 PASS "1 minute kept over a cold start; away 10 s: no lock screen; away 65 s: the lock screen; Immediately, away 2 s: the lock screen (dumps al4-*)"
else row AL-4 FAIL "$al4"; fi

# AL-5
s5=""
for mode in no yes; do
  A shell cmd uimode night "$mode" >/dev/null 2>&1; sleep 2
  if MF_NAME="alp-page-$mode" mf flows/pb1/alp_page.yaml; then snap "alp-page-night-$mode"; else s5="$s5 night $mode: flow alp_page;"; fi
done
A shell cmd uimode night no >/dev/null 2>&1
if [ -z "$s5" ]; then row AL-5 PASS "the page in light and dark for UX (shots alp-page-night-no, alp-page-night-yes)"; else row AL-5 FAIL "$s5"; fi
