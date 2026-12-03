#!/usr/bin/env bash
# The 0.3.0 gate: a near-full photo backup on a low-RAM emulator. Dispatch
# with the workflow's `ram` input (e.g. 2048), kind=debug (run-as), zone UTC.
# 16 entries, each with the generated noise photo (1553730 bytes kept, so
# 24859680 bytes: just under the 25 MiB cap). `dumpsys meminfo` sampled every
# second in the background while each step runs; the peaks against PB Mobile
# Dev's 100-150 MB estimate (a peak well above it is a finding even when the
# row passes). Dart's own heap and image decoding live mostly in native
# memory, so TOTAL PSS is the number that matters, not the Java heap.
# This image raises RAM below 2560 MB to 2560 (seen with ram=2048).
#   LR-1  Back up with a password: the file made (its size logged; copied
#         from cache/export while the share sheet is up), Piggybow alive, no
#         ANR; the peak TOTAL PSS
#   LR-2  Delete everything → Restore from that file: "Your journal is back.",
#         16 photos back, each opening in the viewer; alive, no ANR; the peak
# Each step also gets a 200 ms RSS sampler (fast_start): the rise it reports
# catches the short spike one-second dumpsys samples miss.
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-lowram; mkdir -p "$WORK"
DL=/sdcard/Download; PICS=/sdcard/Pictures; NOISE=16
cleanup(){
  [ -n "${SAMPLER:-}" ] && kill "$SAMPLER" 2>/dev/null
  [ -n "${FAST:-}" ] && fast_stop
  A shell rm -f "$PICS/pb-receipt-noise.jpg" >/dev/null 2>&1
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
# LR_HEAP (set by group-lowram128.sh): the per-app heap limit lowered, as a
# cheaper phone's, on this throwaway CI emulator only: root, setprop, then the
# framework restarted so new processes take it
if [ -n "${LR_HEAP:-}" ]; then
  A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
  sleep 3; A wait-for-device
  echo "$(stamp) heapgrowthlimit before: $(A shell getprop dalvik.vm.heapgrowthlimit | tr -d '\r')"
  A shell setprop dalvik.vm.heapgrowthlimit "$LR_HEAP"
  A shell stop; sleep 3; A shell start
  for k in $(seq 1 60); do
    [ "$(A shell service check package 2>/dev/null | tr -d '\r')" = "Service package: found" ] && [ -n "$(A shell pidof com.android.systemui 2>/dev/null | tr -d '\r')" ] && break
    sleep 3
  done
  sleep 20
  echo "$(stamp) heapgrowthlimit now: $(A shell getprop dalvik.vm.heapgrowthlimit | tr -d '\r') (the framework restarted)"
fi
install_verify || exit $?
echo "$(stamp) the emulator: $(A shell cat /proc/meminfo | tr -d '\r' | grep -E 'MemTotal' ) | heapgrowthlimit $(A shell getprop dalvik.vm.heapgrowthlimit | tr -d '\r') | heapsize $(A shell getprop dalvik.vm.heapsize | tr -d '\r')"

photos(){ A shell run-as "$P" ls -A files/receipt_photos 2>/dev/null | tr -d '\r' | grep -E '\.jpg$'; }
alive(){ [ -n "$(A shell pidof "$P" | tr -d '\r')" ]; }
anr_count(){ A logcat -d 2>/dev/null | grep -c "ANR in $P"; }
sample_start(){ # sample_start <tag>: meminfo every second into $OUT/meminfo-<tag>.txt
  ( while :; do
      echo "== $(date -u +%T)"
      A shell dumpsys meminfo "$P" 2>/dev/null | tr -d '\r' | grep -E 'TOTAL PSS|Java Heap|Native Heap|^ *TOTAL |^ *(Dalvik Heap|Other mmap|Unknown|Gfx dev|GL mtrack|EGL mtrack) '
      sleep 1
    done ) > "$OUT/meminfo-$1.txt" 2>&1 &
  SAMPLER=$!
  fast_start "$1"
}
sample_stop(){ kill "$SAMPLER" 2>/dev/null; wait "$SAMPLER" 2>/dev/null; SAMPLER=; fast_stop; }
# The fast sampler: a ~3 s spike falls between one-second dumpsys samples, so
# VmRSS and RssAnon are read from /proc/<pid>/status every 200 ms by a loop on
# the device itself (no adb round trip per sample); it stops at a marker file.
# RSS counts shared pages whole, so its rise, not its level, is compared.
RSS_STOP=/data/local/tmp/pb-rss-stop; RSS_VIA=
fast_probe(){
  local p; p=$(A shell pidof -s "$P" | tr -d '\r')
  if [ -z "$p" ]; then RSS_VIA=none
  elif A shell "grep -q VmRSS /proc/$p/status" >/dev/null 2>&1; then RSS_VIA=
  elif A shell "run-as $P grep -q VmRSS /proc/$p/status" >/dev/null 2>&1; then RSS_VIA="run-as $P"
  else RSS_VIA=none; fi
  echo "$(stamp) the fast sampler reads /proc/<pid>/status: ${RSS_VIA:-as the shell}"
}
fast_start(){ # fast_start <tag>: into $OUT/rss-<tag>.txt
  FAST=; [ "$RSS_VIA" = none ] && return
  A shell rm -f "$RSS_STOP" >/dev/null 2>&1
  ( A shell "while [ ! -e $RSS_STOP ]; do p=\$(pidof -s $P); [ -n \"\$p\" ] && $RSS_VIA grep -E '^(VmRSS|RssAnon):' /proc/\$p/status 2>/dev/null; echo ==; sleep 0.2; done" | tr -d '\r' > "$OUT/rss-$1.txt" ) &
  FAST=$!
}
fast_stop(){
  [ -n "${FAST:-}" ] || return 0
  A shell touch "$RSS_STOP" >/dev/null 2>&1
  for k in $(seq 1 10); do kill -0 "$FAST" 2>/dev/null || break; sleep 0.5; done
  kill "$FAST" 2>/dev/null; wait "$FAST" 2>/dev/null; FAST=
  A shell rm -f "$RSS_STOP" >/dev/null 2>&1
}
rss_peak(){ # rss_peak <tag>: the first and the largest VmRSS / RssAnon in the 200 ms samples
  [ -s "$OUT/rss-$1.txt" ] || { printf "RSS 200 ms: no samples"; return; }
  awk '/^VmRSS:/ { v = $2; if (!b) b = v; if (v > p) p = v; n++ }
       /^RssAnon:/ { a = $2; if (!ba) ba = a; if (a > pa) pa = a }
       END { printf "RSS 200 ms (%d samples) %.0f to %.0f MB (+%.0f), RssAnon %.0f to %.0f MB (+%.0f)", n, b / 1024, p / 1024, (p - b) / 1024, ba / 1024, pa / 1024, (pa - ba) / 1024 }' "$OUT/rss-$1.txt"
}
peak(){ # peak <tag>: the largest TOTAL PSS (KB) seen, the Java / native heaps at their peaks, and
  # the "Unknown" and "Other mmap" rows at theirs (Dart's own heap is anonymous mmap, not malloc)
  awk '/TOTAL PSS:/ { for (i = 1; i <= NF; i++) if ($i == "PSS:") { v = $(i + 1); if (v > p) p = v } }
       /Java Heap:/ { if ($3 > j) j = $3 } /Native Heap:/ { if ($3 > n) n = $3 }
       /^ *Unknown / { if ($2 > u) u = $2 } /^ *Other mmap / { if ($3 > o) o = $3 }
       END { printf "TOTAL PSS %.0f MB, Java heap %.0f MB, native heap %.0f MB, Unknown %.0f MB, other mmap %.0f MB", p / 1024, j / 1024, n / 1024, u / 1024, o / 1024 }' "$OUT/meminfo-$1.txt"
}
base(){ # base <tag>: the first sample's TOTAL PSS (MB): the app at rest before the step
  awk '/TOTAL PSS:/ { for (i = 1; i <= NF; i++) if ($i == "PSS:") { printf "%.0f", $(i + 1) / 1024; exit } }' "$OUT/meminfo-$1.txt"
}
# LR_TARGET (group-lowram2x.sh): each step's peak rise over the app at rest,
# against LR_TARGET × the backup file's size, on both measures: dumpsys PSS
# (over the lowest of the first 10 one-second samples) and VmRSS (over the
# lowest of the first 25 at 200 ms). The at-rest low makes the rise the
# larger, so the stricter reading.
rise_kb(){ # rise_kb <tag> pss|rss
  case $2 in
    pss) awk '/TOTAL PSS:/ { for (i = 1; i <= NF; i++) if ($i == "PSS:") { v = $(i + 1); break }
                n++; if (n <= 10 && (!lo || v < lo)) lo = v; if (v > p) p = v }
              END { if (n) print p - lo }' "$OUT/meminfo-$1.txt" ;;
    rss) [ -s "$OUT/rss-$1.txt" ] && awk '/^VmRSS:/ { v = $2; n++; if (n <= 25 && (!lo || v < lo)) lo = v; if (v > p) p = v }
              END { if (n) print p - lo }' "$OUT/rss-$1.txt" ;;
  esac
}
target_row(){ # target_row <row> <tag> <file bytes>
  local pss rss v
  pss=$(rise_kb "$2" pss); rss=$(rise_kb "$2" rss)
  v=$(awk -v p="$pss" -v r="$rss" -v f="$3" -v t="$LR_TARGET" 'BEGIN {
        if (p == "" || r == "" || f <= 0) { print "FAIL no samples or no file (PSS rise \"" p "\", RSS rise \"" r "\", file " f ")"; exit }
        pr = p * 1024 / f; rr = r * 1024 / f
        printf "%s the peak rise over rest: PSS +%.0f MB = %.2fx the file, RSS +%.0f MB = %.2fx (target under %sx; the file %.1f MB)", (pr < t && rr < t) ? "PASS" : "FAIL", p / 1024, pr, r / 1024, rr, t, f / 1048576 }')
  row "$1" "${v%% *}" "${v#* }"
}
# LR_CACHE (group-lowram2x.sh): the restore's copy of the picked file
# (cache/restore/picked-*.piggybow) is gone after a restore, and when the
# Restore screen closes without one
picked_count(){ # picked-*.piggybow copies in cache/restore; "unread" when the app's cache can't be listed (no pass by not looking)
  A shell run-as "$P" ls -a cache 2>/dev/null | tr -d '\r' | grep -qx '\.' || { echo unread; return; }
  A shell run-as "$P" ls cache/restore 2>/dev/null | tr -d '\r' | grep -c '^picked-.*\.piggybow$'
}
backup_copy(){
  local name; name=$(A shell run-as "$P" ls cache/export 2>/dev/null | tr -d '\r' | grep -E '^piggybow-backup-[0-9-]+\.piggybow$' | head -1)
  [ -n "$name" ] || { echo 0; return 1; }
  A exec-out run-as "$P" cat "cache/export/$name" > "$WORK/$name"
  A shell "rm -f $DL/piggybow-backup-*.piggybow" >/dev/null 2>&1
  A push "$WORK/$name" "$DL/$name" >/dev/null
  A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$DL/$name" >/dev/null 2>&1
  wc -c < "$WORK/$name" | tr -d ' '
}

# The data
A push "$HERE/fixtures/receipt-noise.jpg" "$PICS/pb-receipt-noise.jpg" >/dev/null
A shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$PICS/pb-receipt-noise.jpg" >/dev/null 2>&1
sleep 2
MF_NAME=150s-lowram mf flows/pb1/150s_home.yaml || { row LR-0 FAIL "the start"; exit 1; }
for i in $(seq 1 $NOISE); do MF_NAME="142e-lr-$i" mf flows/pb1/142e_entry_photo.yaml -e NOTE="Noise$i" || { row LR-0 FAIL "entry $i of $NOISE"; exit 1; }; done
TOTAL=0; for f in $(photos); do TOTAL=$((TOTAL + $(A shell run-as "$P" stat -c %s "files/receipt_photos/$f" | tr -d '\r'))); done
echo "$(stamp) the data: $(photos | grep -c .) photos, $TOTAL bytes kept"
A logcat -c >/dev/null 2>&1
fast_probe

# LR-1
sample_start backup
if MF_NAME=142b-lr mf flows/pb1/142b_backup_here.yaml -e TAG=lowram; then
  SZ=$(backup_copy); sample_stop
  A shell input keyevent KEYCODE_BACK; sleep 3
  PK1="$(peak backup); at rest before it $(base backup) MB; $(rss_peak backup)"; A1=$(anr_count)
  echo "$(stamp) LR-1 the file $SZ bytes; $PK1; ANRs $A1"
  if [ "${SZ:-0}" -gt 0 ] && alive && [ "$A1" = 0 ]; then
    row LR-1 PASS "16 photos ($TOTAL bytes): Back up made a $SZ-byte file, Piggybow alive, no ANR; peaks: $PK1 (estimate 100-150 MB; samples in meminfo-backup.txt)"
  else
    row LR-1 FAIL "the file $SZ bytes, alive: $(alive && echo yes || echo NO), ANRs $A1; $PK1"
  fi
  [ -n "${LR_TARGET:-}" ] && target_row LR-1m backup "${SZ:-0}"
else
  sample_stop; row LR-1 FAIL "flow 142b (Back up; the step is in its log); $(peak backup); alive: $(alive && echo yes || echo NO)"
fi

# LR-2
sample_start restore
if [ "${SZ:-0}" -gt 0 ] && MF_NAME=142c-lr mf flows/pb1/142c_restore.yaml -e NOTE=Noise16 -e TAG=lowram; then
  sample_stop
  BACK=$(photos | grep -c .); PK2="$(peak restore); at rest before it $(base restore) MB; $(rss_peak restore)"
  echo "$(stamp) LR-2 photos back: $BACK; $PK2"
  [ -n "${LR_TARGET:-}" ] && target_row LR-2m restore "$SZ"
  if [ -n "${LR_CACHE:-}" ]; then
    LEFT=$(picked_count)
    if [ "$LEFT" = 0 ]; then row LR-3 PASS "after the restore, no picked-*.piggybow copy left in cache/restore"
    else row LR-3 FAIL "$LEFT picked copies left in cache/restore after the restore: $(A shell run-as "$P" ls -l cache/restore 2>&1 | tr -d '\r' | tr '\n' ' ')"; fi
  fi
  OPEN=0
  for i in $(seq 1 $NOISE); do MF_NAME="lrv-$i" mf flows/pb1/lrv_view.yaml -e NOTE="Noise$i" && OPEN=$((OPEN + 1)); done
  A2=$(anr_count)
  if [ "$BACK" = "$NOISE" ] && [ "$OPEN" = "$NOISE" ] && alive && [ "$A2" = 0 ]; then
    row LR-2 PASS "Delete everything → Restore: 'Your journal is back.', $BACK photos back, each of the $OPEN opened in the viewer (shots lr-viewer-*); alive, no ANR; peaks: $PK2 (estimate 100-150 MB; samples in meminfo-restore.txt)"
  else
    row LR-2 FAIL "photos back $BACK of $NOISE, opened $OPEN, alive: $(alive && echo yes || echo NO), ANRs $A2; $PK2"
  fi
else
  sample_stop; row LR-2 FAIL "the restore (flow 142c; the step is in its log); $(peak restore)"
fi

# LR-4 (LR_CACHE): Me → Restore → the same file picked, then Back out with
# no restore: the copy is in cache/restore while the screen is open (its
# size logged against the file's) and gone once it closes
if [ -n "${LR_CACHE:-}" ] && [ "${SZ:-0}" -gt 0 ]; then
  if MF_NAME=lrc-pick mf flows/pb1/lrc_pick.yaml; then
    HELD=$(A shell run-as "$P" ls -l cache/restore 2>/dev/null | tr -d '\r' | awk '$NF ~ /^picked-.*\.piggybow$/ { print $5; exit }')
    echo "$(stamp) LR-4 while Restore is open: copy ${HELD:-none} bytes (the file $SZ)"
    if MF_NAME=lrc-leave mf flows/pb1/lrc_leave.yaml; then
      sleep 2; LEFT=$(picked_count)
      if [ -n "$HELD" ] && [ "$LEFT" = 0 ]; then
        row LR-4 PASS "picked with Restore open: the copy in cache/restore ($HELD bytes; the file $SZ); Back out of Restore with no restore: gone"
      elif [ -z "$HELD" ] && [ "$LEFT" = 0 ]; then
        row LR-4 INFO "no copy seen in cache/restore while Restore was open (shot lrc-picked), none after"
      else
        row LR-4 FAIL "$LEFT picked copies left after Back out of Restore (held $HELD bytes while open)"
      fi
    else
      row LR-4 FAIL "flow lrc_leave (Back out of Restore; the step is in its log); copies now: $(picked_count)"
    fi
  else
    row LR-4 FAIL "flow lrc_pick (Me → Restore → pick; the step is in its log)"
  fi
fi
