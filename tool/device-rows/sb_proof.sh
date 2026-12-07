#!/usr/bin/env bash
# sb_proof.sh <frame0-window.txt> <t0> <t1> <package>: F-SB-PROOF's verdict on
# which window was on top at frame 0 of a cold start (group-228, DIAG=1).
# The file: line 1 the dump's start (/proc/uptime), then dumpsys window's
# focus lines, then its end (uptime). t0 = frame 0's stamp (taken just before
# screencap 0), t1 = frame 1's (taken after screencap 0 returned).
# A dump is a snapshot at one instant inside [start, end]. A cold start's
# windows go one way only: Android's splash, then the app's, never back. So:
#   splash focused and start >= t1  → the splash was on top at frame 0 (still
#                                     on top after frame 0 was taken)
#   the app focused and end <= t0   → the app's window was on top at frame 0
#   anything else                   → not proven (never inferred)
# Prints one line: "splash proven" | "app proven" | "not proven (<why>)",
# then the offsets from t0.
f=$1 t0=$2 t1=$3 p=$4 num='^[0-9]+\.[0-9]+$'
s0=$(head -1 "$f" 2>/dev/null | tr -d '\r'); e0=$(tail -1 "$f" 2>/dev/null | tr -d '\r')
off(){ awk -v a="$t0" -v b="$1" 'BEGIN { printf "%+.2f", b - a }'; }
if ! printf '%s' "$t0" | grep -qE "$num" || ! printf '%s' "$t1" | grep -qE "$num"; then echo "not proven (no frame stamps: t0 '$t0', t1 '$t1')"; exit 0; fi
if ! printf '%s' "$s0" | grep -qE "$num" || ! printf '%s' "$e0" | grep -qE "$num" || [ "$(wc -l < "$f" 2>/dev/null | tr -d ' ')" -lt 2 ]; then
  echo "not proven (the dump has no start or end stamp: start '${s0:-none}', end '${e0:-none}')"; exit 0; fi
FOC=$(sed '1d;$d' "$f" | tr -d '\r' | grep -m1 'mCurrentFocus' | sed 's/^ *//')
if printf '%s' "$FOC" | grep -q 'Splash Screen'; then W=splash; elif printf '%s' "$FOC" | grep -qF "$p"; then W=app; else W=other; fi
AT="dump $(off "$s0")s..$(off "$e0")s, frame 1 at $(off "$t1")s; focus: ${FOC:-none}"
if [ "$W" = splash ] && awk -v s="$s0" -v t="$t1" 'BEGIN { exit !(s >= t) }'; then echo "splash proven ($AT)"
elif [ "$W" = app ] && awk -v e="$e0" -v t="$t0" 'BEGIN { exit !(e <= t) }'; then echo "app proven ($AT)"
elif [ "$W" = splash ]; then echo "not proven (the splash focused, but the dump began before frame 1's stamp: $AT)"
elif [ "$W" = app ]; then echo "not proven (the app focused, but the dump ended after frame 0's stamp: $AT)"
else echo "not proven (neither window focused in the dump: $AT)"; fi
