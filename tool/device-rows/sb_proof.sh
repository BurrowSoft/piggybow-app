#!/usr/bin/env bash
# sb_proof.sh <frame0-window.txt> <t0> <t1> <package> [frame 0's reading] [the launcher's reading] [the focus line just before the launcher's screencap]:
# F-SB-PROOF's verdict on which window was on top at frame 0 of a cold start
# (group-228, DIAG=1). Host-tested by sb_proof_test.sh.
# The file: line 1 the dump's start (/proc/uptime), then dumpsys window's
# lines, then its end (uptime). t0 = frame 0's stamp (taken just before
# screencap 0), t1 = frame 1's (taken after screencap 0 returned). The
# readings are sb_read.pl's ("bg=<cream|ink|other>(n) icons=… flat=<yes|no>"):
# frame 0's, and the launcher's from a screencap taken just before am start.
# The window on top: mCurrentFocus; while it's null (Android's splash takes no
# focus), mTopFullscreenOpaqueWindowState, the window drawn under the bar.
# A dump is a snapshot at one instant inside [start, end]. A cold start's
# windows go one way: the launcher, then Android's splash, then the app's,
# never back. So:
#   a system window (the splash or the launcher) on top and start >= t1
#       → "system window (not the app)": the app's window wasn't on top while
#         frame 0 was taken (t0..t1); which system window, the dump can't say
#   "splash" is a separate pixel check, only when the dump shows the splash
#   (the launcher after frame 1 means frame 0 was the launcher too):
#     frame 0's pixels flat cream or ink (the splash's background), and the
#     launcher's own pixels, measured before am start, NOT flat cream or ink
#       → "splash (system window, not the app; …)"
#     no launcher reading, a reading taken while the focus wasn't the
#     launcher (a dialog, say), or one that looks like the splash's
#       → "system window (…)" with the reason
#   the app's own window on top and end <= t0 → "app proven"
#   a dump whose focus blocks, or top-fullscreen blocks, name different
#     windows → "not proven (… blocks that disagree …)" (interim, run
#     47936304004: dumpsys prints these per section; the section and display
#     headers are now in the dump, to pick the live block later)
#   anything else → "not proven (<why>)", never inferred
f=$1 t0=$2 t1=$3 p=$4 r0=${5:-} rl=${6:-} lf=${7:-} num='^[0-9]+\.[0-9]+$'
s0=$(head -1 "$f" 2>/dev/null | tr -d '\r'); e0=$(tail -1 "$f" 2>/dev/null | tr -d '\r')
off(){ awk -v a="$t0" -v b="$1" 'BEGIN { printf "%+.2f", b - a }'; }
if ! printf '%s' "$t0" | grep -qE "$num" || ! printf '%s' "$t1" | grep -qE "$num"; then echo "not proven (no frame stamps: t0 '$t0', t1 '$t1')"; exit 0; fi
if ! printf '%s' "$s0" | grep -qE "$num" || ! printf '%s' "$e0" | grep -qE "$num" || [ "$(wc -l < "$f" 2>/dev/null | tr -d ' ')" -lt 2 ]; then
  echo "not proven (the dump has no start or end stamp: start '${s0:-none}', end '${e0:-none}')"; exit 0; fi
# More than one focus block, or top-fullscreen block, naming different windows
# (run 47936304004: the launcher's, then focus null with the splash on top):
# which one is the live state isn't known, so nothing is inferred.
for k in mCurrentFocus mTopFullscreenOpaqueWindowState; do
  ALL=$(sed '1d;$d' "$f" | tr -d '\r' | grep "$k=" | sed 's/^ *//' | awk '!seen[$0]++')
  N=$(printf '%s\n' "$ALL" | grep -c "$k=")
  if [ "$N" -gt 1 ]; then echo "not proven (the dump has $N $k blocks that disagree: $(printf '%s' "$ALL" | tr '\n' '|' | sed 's/|/ | /g'); dump $(off "$s0")s..$(off "$e0")s, frame 1 at $(off "$t1")s)"; exit 0; fi
done
FOC=$(sed '1d;$d' "$f" | tr -d '\r' | grep -m1 'mCurrentFocus' | sed 's/^ *//')
BY=focus; WIN=$FOC
if [ -z "$FOC" ] || printf '%s' "$FOC" | grep -q 'mCurrentFocus=null'; then
  BY="top fullscreen window (focus null)"; WIN=$(sed '1d;$d' "$f" | tr -d '\r' | grep -m1 'mTopFullscreenOpaqueWindowState' | sed 's/^ *//'); fi
if printf '%s' "$WIN" | grep -q 'Splash Screen'; then W=splash
elif printf '%s' "$WIN" | grep -qiE 'launcher'; then W=launcher
elif printf '%s' "$WIN" | grep -qF "$p"; then W=app
else W=other; fi
AT="dump $(off "$s0")s..$(off "$e0")s, frame 1 at $(off "$t1")s; by $BY: ${WIN:-none}"
after_t1(){ awk -v s="$s0" -v t="$t1" 'BEGIN { exit !(s >= t) }'; }
reading(){ printf '%s' "$1" | grep -qE '(^| )bg=(cream|ink|other)\([0-9]+\) .*flat=(yes|no)( |$)'; }
splashlike(){ printf '%s' "$1" | grep -qE '(^| )bg=(cream|ink)\(' && printf '%s' "$1" | grep -qE '(^| )flat=yes( |$)'; }
if [ "$W" = splash ] || [ "$W" = launcher ]; then
  if ! after_t1; then echo "not proven (the $W on top, but the dump began before frame 1's stamp: $AT)"; exit 0; fi
  if [ "$W" = launcher ]; then echo "system window (not the app; the launcher on top after frame 1: ${r0:-no reading}; $AT)"
  elif ! splashlike "$r0"; then echo "system window (not the app; frame 0's pixels don't single out the splash: ${r0:-no reading}; $AT)"
  elif ! reading "$rl"; then echo "system window (not the app; no launcher reading to tell the splash from it: ${rl:-none}; frame 0: $r0; $AT)"
  elif ! printf '%s' "$lf" | grep -qE 'mCurrentFocus=Window\{.*[Ll]auncher'; then
    echo "system window (not the app; no launcher reading to tell the splash from it: the focus before that screencap wasn't the launcher: ${lf:-none}; frame 0: $r0; $AT)"
  elif splashlike "$rl"; then echo "system window (not the app; the launcher's own pixels look like the splash's: $rl; frame 0: $r0; $AT)"
  else echo "splash (system window, not the app; frame 0's pixels flat with the splash's background: $r0; the launcher's before am start: $rl, focus $lf; $AT)"; fi
elif [ "$W" = app ]; then
  if awk -v e="$e0" -v t="$t0" 'BEGIN { exit !(e <= t) }'; then echo "app proven ($AT)"
  else echo "not proven (the app on top, but the dump ended after frame 0's stamp: $AT)"; fi
else echo "not proven (no splash, launcher or app on top in the dump: $AT)"; fi
