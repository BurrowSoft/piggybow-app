#!/usr/bin/env bash
# sb_proof_test.sh: host tests for sb_proof.sh (F-SB-PROOF). Run locally:
#   bash tool/device-rows/sb_proof_test.sh
# No phone, no CI row. Each case is: want-prefix, then sb_proof.sh's arguments.
# A red control ("red") names a verdict the case must NOT give: it fails if
# the script ever gives it. Exit 0 only when every case and control holds.
HERE=$(cd "$(dirname "$0")" && pwd); PR="$HERE/sb_proof.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
P=com.burrowsoft.piggybow
w(){ local f=$1 s=$2 e=$3; shift 3; { echo "$s"; printf '%s\n' "$@"; echo "$e"; } > "$T/$f"; }
SPL='mTopFullscreenOpaqueWindowState=Window{a u0 Splash Screen com.burrowsoft.piggybow}'
LAU='mTopFullscreenOpaqueWindowState=Window{b u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity}'
NUL='mCurrentFocus=null'
w spl_late 100.30 100.40 "$NUL" "$SPL"
w spl_early 100.10 100.40 "$NUL" "$SPL"
w lau_late 100.30 100.40 "$NUL" "$LAU"
w lau_early 100.10 100.40 "$NUL" "$LAU"
w lau_focus 100.30 100.40 'mCurrentFocus=Window{d u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity}'
w app_ok 99.80 99.95 "mCurrentFocus=Window{c u0 $P/$P.MainActivity}"
w app_late 99.90 100.10 "mCurrentFocus=Window{c u0 $P/$P.MainActivity}"
w other 100.30 100.40 "$NUL" 'mTopFullscreenOpaqueWindowState=Window{e u0 com.android.systemui}'
w nostamp x 100.40 "$NUL" "$SPL"
printf '100.30\n' > "$T/onlystart"
# run 47936304004's frame-0 dump shape: a launcher focus block, then focus null with the splash on top
w two_blocks 100.30 100.40 \
  '  mCurrentFocus=Window{19aa13d u0 com.google.android.apps.nexuslauncher/com.google.android.apps.nexuslauncher.NexusLauncherActivity}' \
  '  mFocusedApp=ActivityRecord{e7cc619 u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity t7}' \
  '    mTopFullscreenOpaqueWindowState=Window{19aa13d u0 com.google.android.apps.nexuslauncher/com.google.android.apps.nexuslauncher.NexusLauncherActivity}' \
  '      Window #3: WindowStateAnimator{d3d3bbe Splash Screen com.burrowsoft.piggybow}' \
  '  mCurrentFocus=null' \
  '  mFocusedApp=ActivityRecord{6859f4f u0 com.burrowsoft.piggybow/.MainActivity t9}' \
  '    mTopFullscreenOpaqueWindowState=Window{d8ff237 u0 Splash Screen com.burrowsoft.piggybow}'
# the same splash state printed twice (two sections that agree): not a disagreement
w same_twice 100.30 100.40 "$NUL" "$SPL" "$NUL" "$SPL"
# focus agrees (null twice) but the top fullscreen windows don't
w top_differ 100.30 100.40 "$NUL" "$SPL" "$NUL" "$LAU"
CREAM='bg=cream(246) icons=white(310) flat=yes'; INK='bg=ink(30) icons=white(300) flat=yes'
OTHER='bg=other(140) icons=white(200) flat=no'; CNF='bg=cream(246) icons=dark(90) flat=no'
LWALL='bg=other(120) icons=white(260) flat=no'   # a launcher with a picture wallpaper
LFLAT='bg=cream(240) icons=dark(180) flat=yes'   # a launcher whose wallpaper is flat and light
LFOC='mCurrentFocus=Window{f u0 com.google.android.apps.nexuslauncher/com.google.android.apps.nexuslauncher.NexusLauncherActivity}'
DLG='mCurrentFocus=Window{g u0 Application Not Responding: com.android.systemui}'
n=0 bad=0
run(){ local f=$1; shift; bash "$PR" "$T/$f" "$@"; }
ok(){ local want=$1 got; shift; got=$(run "$@"); n=$((n+1))
  case "$got" in "$want"*) echo "ok   $n: ${got%%; dump*}";; *) bad=$((bad+1)); echo "FAIL $n want '$want': $got";; esac; }
red(){ local not=$1 got; shift; got=$(run "$@"); n=$((n+1))
  case "$got" in "$not"*) bad=$((bad+1)); echo "FAIL $n (red control) gave '$not': $got";; *) echo "ok   $n (red control, not '$not'): ${got%%; dump*}";; esac; }
# the splash in the dump
ok  "not proven (the splash on top, but the dump began before"      spl_early 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "splash (system window, not the app; frame 0's pixels flat"     spl_late 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "splash (system window"                                         spl_late 100.00 100.20 $P "$INK" "$LWALL" "$LFOC"
ok  "system window (not the app; frame 0's pixels don't single out the splash: bg=other" spl_late 100.00 100.20 $P "$OTHER" "$LWALL" "$LFOC"
ok  "system window (not the app; frame 0's pixels don't single out the splash: bg=cream(246) icons=dark(90) flat=no" spl_late 100.00 100.20 $P "$CNF" "$LWALL" "$LFOC"
ok  "system window (not the app; frame 0's pixels don't single out the splash: no reading" spl_late 100.00 100.20 $P
ok  "system window (not the app; frame 0's pixels don't single out the splash: unread" spl_late 100.00 100.20 $P unread "$LWALL" "$LFOC"
# the launcher's own pixels (measured before am start)
ok  "system window (not the app; the launcher's own pixels look like the splash's: bg=cream(240)" spl_late 100.00 100.20 $P "$CREAM" "$LFLAT" "$LFOC"
ok  "system window (not the app; no launcher reading to tell the splash from it: none" spl_late 100.00 100.20 $P "$CREAM"
ok  "system window (not the app; no launcher reading to tell the splash from it: unread" spl_late 100.00 100.20 $P "$CREAM" unread "$LFOC"
ok  "system window (not the app; no launcher reading to tell the splash from it: the focus before that screencap wasn't the launcher: mCurrentFocus=Window{g" spl_late 100.00 100.20 $P "$CREAM" "$LWALL" "$DLG"
ok  "system window (not the app; no launcher reading to tell the splash from it: the focus before that screencap wasn't the launcher: mCurrentFocus=null" spl_late 100.00 100.20 $P "$CREAM" "$LWALL" mCurrentFocus=null
ok  "system window (not the app; no launcher reading to tell the splash from it: the focus before that screencap wasn't the launcher: none" spl_late 100.00 100.20 $P "$CREAM" "$LWALL"
# the launcher in the dump: never "splash"
ok  "not proven (the launcher on top, but the dump began before"    lau_early 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "system window (not the app; the launcher on top after frame 1: bg=other" lau_late 100.00 100.20 $P "$OTHER" "$LWALL" "$LFOC"
ok  "system window (not the app; the launcher on top after frame 1: bg=cream" lau_late 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "system window (not the app; the launcher"                      lau_focus 100.00 100.20 $P "$OTHER" "$LWALL" "$LFOC"
# the app (reachable here only: on a phone the dump starts after frame 0)
ok  "app proven (dump -0.20s..-0.05s"                               app_ok 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "not proven (the app on top, but the dump ended after"          app_late 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "not proven (no splash, launcher or app on top"                 other 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
# stamps
ok  "not proven (no frame stamps"                                   spl_late "" 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "not proven (no frame stamps"                                   spl_late 100.00 abc $P "$CREAM" "$LWALL" "$LFOC"
ok  "not proven (the dump has no start or end stamp"                nostamp 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "not proven (the dump has no start or end stamp"                onlystart 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "not proven (the dump has no start or end stamp"                missing 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "splash (system window"                                         spl_late 100.00 100.30 $P "$CREAM" "$LWALL" "$LFOC"
ok  "not proven (the splash on top, but the dump began before"      spl_late 100.00 100.31 $P "$CREAM" "$LWALL" "$LFOC"
# blocks that disagree (interim rule: nothing inferred)
ok  "not proven (the dump has 2 mCurrentFocus blocks that disagree: mCurrentFocus=Window{19aa13d" two_blocks 100.00 100.20 $P "$OTHER" "$LWALL" "$LFOC"
ok  "not proven (the dump has 2 mTopFullscreenOpaqueWindowState blocks that disagree"          top_differ 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
ok  "splash (system window"                                         same_twice 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
# red controls: each would be a wrong verdict
red "system window"  two_blocks 100.00 100.20 $P "$OTHER" "$LWALL" "$LFOC"
red "splash"         top_differ 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
red "not proven"     same_twice 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
red "app proven"     spl_late 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
red "splash"         lau_late 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
red "splash"         spl_late 100.00 100.20 $P "$OTHER" "$LWALL" "$LFOC"
red "splash"         spl_late 100.00 100.20 $P "$CREAM" "$LFLAT" "$LFOC"
red "splash"         spl_late 100.00 100.20 $P "$CREAM"
red "system window"  spl_early 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
red "app proven"     app_late 100.00 100.20 $P "$CREAM" "$LWALL" "$LFOC"
red "splash"         spl_late 100.00 100.20 $P "$CREAM" "$LWALL" "$DLG"
red "splash"         spl_late 100.00 100.20 $P "$CREAM" "$LWALL"
echo "sb_proof_test: $n cases, $bad failed"; [ "$bad" = 0 ]
