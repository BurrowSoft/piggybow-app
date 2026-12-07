#!/usr/bin/env bash
# #231 timed (backup format v2 on a release build), kind release (staging
# release: R8, the same Kotlin as the store's), zone UTC. No run-as here: the
# journal is made in the UI (flow fj_full), the waits are read from the
# screen. The bar (PB UX & PM, 7 Dec): a FAIL past 30 s, or an ANR, or frames
# that stop drawing; over 10 s flagged (INFO); a shot at about +1 s into each
# wait that shows it's working (the button busy, not a frozen form).
#   T-B  Me → Back up (a 21-character dummy password): from the tap on Back
#        up to the share sheet
#   T-R  a fresh install, onboarding's Restore of the v2 fixture
#        (fixtures/v2-node-pw9.piggybow: group-231's journal, resealed by the
#        Node tool, password abcdefghi): from the tap on Restore to "Your
#        journal is back"
# Each: the seconds as a bracket (/proc/uptime round each look: after the
# last look without the end began, before the first look with it ended), the frames the app drew
# during the wait (dumpsys gfxinfo, reset at the tap), am_anr in the event
# log, and whether Back up / Restore read disabled at +1 s.
# On master (the control) T-R fails: master's reader shows "made by a newer
# Piggybow" for a v2 file. T-B there is master's v1 (Argon2id) time, recorded.
. "$(dirname "$0")/lib.sh"
guard_emulator
DL=/sdcard/Download; PICS=/sdcard/Pictures
PW=correct-horse-battery; PW8=abcdefgh; PW9=abcdefghi
FIX="$HERE/fixtures/v2-node-pw9.piggybow"
FIX1="$HERE/fixtures/v1-master-pw8.piggybow"   # master's build made it (V1-8's v1 file), the same test journal
cleanup(){
  A shell rm -f "$PICS/pb-receipt-test.jpg" >/dev/null 2>&1
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit; exit 0   # rows_exit exits 1 on a fail; else 0, not the last command's status (run 47799682445 went red with 0 fails)
}
trap cleanup EXIT
install_verify || exit $?

dump(){ local k; for k in 1 2 3; do rm -f "${OUT:?}/${1:?}.xml"; A shell uiautomator dump /sdcard/231t.xml >/dev/null 2>&1; A pull /sdcard/231t.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/231t.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 1; done; return 1; }
up(){ A shell "cut -d' ' -f1 /proc/uptime" | tr -d '\r'; }   # quoted whole: adb joins the args and drops the quoted space (run 47781360962)
frames(){ A shell dumpsys gfxinfo "$P" 2>/dev/null | tr -d '\r' | grep -m1 -oE 'Total frames rendered: [0-9]+' | grep -oE '[0-9]+$'; }
anrs(){ A logcat -d -b events 2>/dev/null | tr -d '\r' | grep -E 'am_anr' | grep -c "$P"; }
enabled_of(){ grep -oE "<node [^>]*resource-id=\"$2\"[^>]*>" "$OUT/$1.xml" | grep -oE 'enabled="[a-z]+"' | head -1 | cut -d'"' -f2; }
anim(){ # anim <x1,y1,x2,y2>: pixels changed in the box between two captures ~0.3 s apart (Flutter draws on its own surface, which gfxinfo doesn't count)
  A shell "screencap /data/local/tmp/an0.raw; sleep 0.3; screencap /data/local/tmp/an1.raw" >/dev/null 2>&1
  A pull /data/local/tmp/an0.raw "${T:?}/an0.raw" >/dev/null 2>&1; A pull /data/local/tmp/an1.raw "${T:?}/an1.raw" >/dev/null 2>&1
  perl "$HERE/px_diff.pl" "${T:?}/an0.raw" "${T:?}/an1.raw" "$1"; rm -f "${T:?}/an0.raw" "${T:?}/an1.raw"; }
timed(){ # timed <row> <button id> <end regex in the dump> <label>
  # Each look is bracketed by the device clock (/proc/uptime) before and after it (a shot and a dump take seconds): the end
  # came after the last look without it began (lo) and before the first look with it ended (hi); the gates use hi.
  local row=$1 id=$2 end=$3 label=$4 BB t0 tb ta pb=0 lo hi i got=0 early=0 en F AN fl="" BUSY BOX AM="" MOV=0 STILL=0 a HIN="" PR=${5:-}   # the probe regex, kept: set -- below takes the positional args
  dump "$row-form"; BB=$(perl "$HERE/dump_in.pl" "$OUT/$row-form.xml" "$id" bounds 2>/dev/null)
  printf '%s' "$BB" | grep -qE '^[0-9]+ [0-9]+ [0-9]+ [0-9]+$' || { row "$row" FAIL "$label: no $id in the dump ($BB)"; return; }
  set -- $BB
  BOX="$1,$2,$3,$4"
  A logcat -c -b events >/dev/null 2>&1; A shell dumpsys gfxinfo "$P" reset >/dev/null 2>&1
  # A fast probe (only with a 5th argument, a regex for the focused window at the end, e.g. the share sheet): a loop on the
  # device, each pass ~0.2 s, prints the start of the last pass without the end and the end of the first pass with it (run
  # 47799682445: the slow first look alone took 11.6 s, too coarse for the 10 s bar)
  local FP="" FAST="" FLO FHI
  rm -f "${T:?}/fast.txt"
  if [ -n "$PR" ]; then
    A shell 'ps=0; n=0; while [ $n -lt 300 ]; do s=$(cut -d" " -f1 /proc/uptime); if dumpsys window | grep mCurrentFocus | grep -qE "'"$PR"'"; then e=$(cut -d" " -f1 /proc/uptime); echo "$ps $e"; exit 0; fi; ps=$s; n=$((n+1)); done; echo none' > "$T/fast.txt" 2>&1 &
    FP=$!; sleep 0.3
  fi
  t0=$(up); A shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 ))
  sleep 0.8; tb=$(up); a=$(anim "$BOX"); AM="$AM $a"; snap "231t-$row-1s"; dump "$row-1s"; ta=$(up); en=$(enabled_of "$row-1s" "$id")
  if grep -qiE "$end" "$OUT/$row-1s.xml"; then got=1; early=1; lo=0; hi=$ta; else pb=$tb; fi
  for i in $(seq 1 60); do [ $got = 1 ] && break
    tb=$(up); a=$(anim "$BOX"); dump "$row-w"; ta=$(up)
    if grep -qiE "$end" "$OUT/$row-w.xml"; then got=1; lo=$pb; hi=$ta; break; fi
    AM="$AM $a"
    pb=$tb; [ "$(awk -v a="$t0" -v b="$ta" 'BEGIN { print (b - a > 40) }')" = 1 ] && break
  done
  F=$(frames); AN=$(anrs); snap "231t-$row-end"
  NEWER=$(cat "$OUT/$row-w.xml" "$OUT/$row-1s.xml" 2>/dev/null | grep -c "newer Piggybow")
  if [ $got = 0 ]; then row "$row" FAIL "$label: the end never shown within 40 s (the last dump $row-w.xml; master's 'made by a newer Piggybow' in a dump: $NEWER (else see the end shot); Back up/Restore enabled at +1 s: '$en'; frames $F; ANRs $AN; shots 231t-$row-1s, 231t-$row-end)"; return; fi
  { printf '%s %s %s' "$t0" "$hi" "$lo" | grep -qE '^[0-9]+\.[0-9]+ [0-9]+\.[0-9]+ [0-9]+(\.[0-9]+)?$'; } || { row "$row" FAIL "$label: the timing not read (uptime '$t0' '$lo' '$hi'): no pass by not looking"; return; }
  LO=$(awk -v a="$t0" -v b="$lo" 'BEGIN { d = b - a; if (b == 0 || d < 0) d = 0; printf "%.1f", d }'); HI=$(awk -v a="$t0" -v b="$hi" 'BEGIN { printf "%.1f", b - a }')
  echo "$(stamp) $row: the end between $LO and $HI s after the tap (the looks); at the first look $id enabled='$en'; frames drawn ${F:-?}; ANRs $AN"
  if [ -n "$FP" ]; then
    wait "$FP" 2>/dev/null; FAST=$(tr -d '\r' < "$T/fast.txt" | tail -1)
    echo "$(stamp) $row fast probe ('$PR' focused): '$FAST'"
    if printf '%s' "$FAST" | grep -qE '^[0-9]+(\.[0-9]+)? [0-9]+\.[0-9]+$'; then
      set -- $FAST
      FLO=$(awk -v a="$t0" -v b="$1" 'BEGIN { d = b - a; if (b == 0 || d < 0) d = 0; printf "%.1f", d }'); FHI=$(awk -v a="$t0" -v b="$2" 'BEGIN { printf "%.1f", b - a }')
      # the probe's bracket, when tighter, is the one the gates use (both in the row)
      if [ "$(awk -v f="$FHI" -v h="$HI" 'BEGIN { print (f < h) }')" = 1 ]; then LO="$FLO"; HI="$FHI (the fast probe; the looks' bound was $HI)"; HIN=$FHI; fi
    else echo "$(stamp) $row fast probe: no bracket read ('$FAST'); the looks' bracket stands"; fi
  fi
  [ -n "$HIN" ] || HIN=$HI
  [ "${AN:-0}" = 0 ] || fl="$fl an ANR in the event log ($AN);"
  if [ $early = 1 ]; then BUSY="done before the first look ended (no busy state left to see)"
  else
    [ "$en" = false ] && BUSY="$id busy at the first look (shot 231t-$row-1s)" || fl="$fl $id not busy at the first look (enabled='$en');"
    for a in $AM; do case "$a" in *[!0-9]*) fl="$fl a capture not read ($a);" ;; *) if [ "$a" -gt 30 ]; then MOV=$((MOV + 1)); else STILL=$((STILL + 1)); fi ;; esac; done
    [ $MOV -ge 1 ] && [ $STILL = 0 ] || fl="$fl the button's box still in $STILL of $((MOV + STILL)) looks while waiting (changed px per look:$AM): stopped drawing?;"
    BUSY="$BUSY, its spinner moving at every look while waiting (changed px:$AM)"
  fi
  [ "$(awk -v s="$HIN" 'BEGIN { print (s > 30) }')" = 1 ] && fl="$fl past 30 s (at most $HI);"
  if [ -z "$fl" ]; then row "$row" PASS "$label: the end between $LO and $HI s after the tap, no ANR, $BUSY (gfxinfo frames ${F:-?}: Android's views only, for the record)"
  else row "$row" FAIL "$label: the end between $LO and $HI s;$fl (shots 231t-$row-1s, 231t-$row-end)"; fi
  [ "$(awk -v s="$HIN" 'BEGIN { print (s > 10) }')" = 1 ] && row "${row}x" INFO "$label: the end between $LO and $HI s, its bound over 10 s: flagged to PB UX & PM"; return 0
}

A push "$HERE/fixtures/receipt-test.jpg" "$PICS/pb-receipt-test.jpg" >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PICS/pb-receipt-test.jpg" >/dev/null 2>&1; sleep 2

# --- T-B
if MF_NAME=150s-tb mf flows/pb1/150s_home.yaml && MF_NAME=fj-tb mf flows/pb1/fj_full.yaml -e NOTE=Round1 -e WANT=Kettle && MF_NAME=231p-tb mf flows/pb1/231p_backup_ready.yaml -e PW=$PW; then
  timed T-B backup-go 'sharing 1 file' "Back up (release build, a full journal with a photo)" 'Chooser|Resolver'
  A shell input keyevent KEYCODE_BACK; sleep 2
else row T-B FAIL "the seed or the backup form (flows 150s / fj_full / 231p)"; fi

# --- T-R
if [ -s "$FIX" ]; then
  A uninstall "$P" >/dev/null 2>&1; echo "$(stamp) T-R a fresh install: $(A install "$APK" | tail -1)"
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  N=piggybow-backup-$(date -u +%F).piggybow; A push "$FIX" "$DL/$N" >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$N" >/dev/null 2>&1; sleep 1
  if MF_NAME=231q-tr mf flows/pb1/231q_restore_ready.yaml -e PW=$PW9; then
    dump tr-ready
    if grep -q 'resource-id="restore-go"' "$OUT/tr-ready.xml"; then timed T-R restore-go 'Your journal is back\.' "Restore of the v2 fixture (release build, a fresh install; file sha256 $(sha256sum "$FIX" | cut -c1-64))"
    else row T-R FAIL "the v2 fixture (sha256 $(sha256sum "$FIX" | cut -c1-64)) not taken: no password field; the screen says: $(grep -oE 'text="[^"]{6,}"' "$OUT/tr-ready.xml" | head -3 | tr '\n' ' ') (tr-ready.xml)"; snap 231t-T-R-refused; fi
  else row T-R FAIL "flow 231q (onboarding's Restore with the fixture)"; fi
else row T-R FAIL "no fixture at fixtures/v2-node-pw9.piggybow"; fi

# --- T-R1: the same timing for master's v1 fixture (Argon2id, 8 characters),
# so Restore compares on both builds
if [ -s "$FIX1" ]; then
  A uninstall "$P" >/dev/null 2>&1; echo "$(stamp) T-R1 a fresh install: $(A install "$APK" | tail -1)"
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  N=piggybow-backup-$(date -u +%F).piggybow; A push "$FIX1" "$DL/$N" >/dev/null; A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$N" >/dev/null 2>&1; sleep 1
  if MF_NAME=231q-tr1 mf flows/pb1/231q_restore_ready.yaml -e PW=$PW8; then
    dump tr1-ready
    if grep -q 'resource-id="restore-go"' "$OUT/tr1-ready.xml"; then timed T-R1 restore-go 'Your journal is back\.' "Restore of master's v1 fixture (release build, a fresh install; file sha256 $(sha256sum "$FIX1" | cut -c1-64))"
    else row T-R1 FAIL "the v1 fixture (sha256 $(sha256sum "$FIX1" | cut -c1-64)) not taken: no password field; the screen says: $(grep -oE 'text="[^"]{6,}"' "$OUT/tr1-ready.xml" | head -3 | tr '\n' ' ') (tr1-ready.xml)"; snap 231t-T-R1-refused; fi
  else row T-R1 FAIL "flow 231q (onboarding's Restore with the v1 fixture)"; fi
else row T-R1 INFO "no fixture at fixtures/v1-master-pw8.piggybow yet"; fi
