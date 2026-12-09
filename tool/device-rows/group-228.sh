#!/usr/bin/env bash
# #228 (the launch screen follows Me → Appearance on Android 12+), kind
# plus-owned (a build with the home-screen widget, for SB9), zone UTC, API 34.
# The phone's theme set with `cmd uimode night`, the app's in Me → Appearance
# BEFORE each measured cold start (the mode is told to Android when it
# changes). Each cold start: a force-stop, then the launch and an on-device
# burst of raw screen captures to about +1.5 s, then one at about +3 s
# (/proc/uptime beside each). Each frame is read for the status bar's
# background (cream or ink, at the bar's centre) and whether its icons read on
# it (sb_read.pl); the first frame and +3 s are kept as PNGs for a look.
# Frames before the app's window (the launcher: its wallpaper isn't one flat
# colour, sb_read flat=no) are skipped, not counted.
# A row is green when every frame's icons read, the +3 s frame is the app's
# choice, and the app's choice, once shown, stays (at most the first frame
# may still be the phone's: Android's own preview, noted).
#   SB1 phone light, app Dark     SB2 phone dark, app Light (x3: SB2b, SB2c)
#   SB3 light, Light   SB4 dark, Dark   SB5 light, System   SB6 dark, System
#   SB7 phone light, app Light, then Dark in Me, then the cold start
#   SB8 after SB1's set-up: Me → Delete all my data, then a cold start: the
#       phone's again
#   SB9 phone dark, app Light: the home-screen widget still the phone's (dark)
# Run on master first (the control: SB1, SB2 and SB7 red there), then on the
# PR's head.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell cmd uimode night no >/dev/null 2>&1
  A shell rm -f /data/local/tmp/sb*.raw /data/local/tmp/sbt.txt >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
W=$(A shell wm size | tr -d '\r' | sed -n 's/^Physical size: \([0-9]*\)x\([0-9]*\)$/\1 \2/p' | tail -1); SW=${W% *}; SH=${W#* }
echo "$(stamp) device: $(A shell getprop ro.build.version.sdk | tr -d '\r') (API), screen ${SW}x$SH"
SBR="perl $HERE/sb_read.pl"
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/228.xml >/dev/null 2>&1; A pull /sdcard/228.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/228.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }

phone(){ A shell cmd uimode night "$1" >/dev/null 2>&1; sleep 2; echo "$(stamp) the phone's theme: $(A shell cmd uimode night | tr -d '\r')"; }
app(){ MF_NAME="228a-$2" mf flows/pb1/228a_appearance.yaml -e MODE="$1"; }
cold(){ # cold <tag>: a force-stop and a cold start with a capture burst; SEQ = each frame's reading
  local i t0 f r R0="" DG="" D0=""; SEQ=""
  # DIAG=1 (the SB2 starts, F-SB-2): `dumpsys window` at about +0.1 s, in the background beside the burst: which window is on top then (the Splash Screen window or Piggybow's)
  [ "${DIAG:-0}" = 1 ] && DG="(sleep 0.1; cut -d' ' -f1 /proc/uptime > /data/local/tmp/sbw.txt; dumpsys window | grep -E 'WINDOW MANAGER|Display: mDisplayId=|mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState|Splash Screen' >> /data/local/tmp/sbw.txt) &"
  # DIAG=1, frame 0 (F-SB-PROOF part 2): frame 0 is bracketed in the phone's shell, in
  # one line, with no background step: dump A, frame 0's stamp, screencap 0, an end
  # stamp, dump B (/data/local/tmp/sbx.txt: "A <t>", A's lines, "A_END <t>",
  # "F0_END <t>", "B <t>", B's lines, "B_END <t>"). The burst's loop then goes on from
  # frame 1. The windows go one way (the launcher, the splash, the app), so when A and
  # B name the same window, it was on top for all of frame 0; anything else is "not
  # proven" (sb_proof.sh --bracket). Frame 0 comes one dump later than without DIAG:
  # 228p only, never in a release pass. Single quotes: the phone's shell expands it.
  [ "${DIAG:-0}" = 1 ] && D0='G="WINDOW MANAGER|Display: mDisplayId=|mCurrentFocus|mFocusedApp|mTopFullscreenOpaqueWindowState|Splash Screen"; X=/data/local/tmp/sbx.txt; echo "A $(cut -d" " -f1 /proc/uptime)" > $X; dumpsys window | grep -E "$G" >> $X; echo "A_END $(cut -d" " -f1 /proc/uptime)" >> $X; cut -d" " -f1 /proc/uptime >> /data/local/tmp/sbt.txt; screencap /data/local/tmp/sb0.raw; echo "F0_END $(cut -d" " -f1 /proc/uptime)" >> $X; echo "B $(cut -d" " -f1 /proc/uptime)" >> $X; dumpsys window | grep -E "$G" >> $X; echo "B_END $(cut -d" " -f1 /proc/uptime)" >> $X; i=1; '
  A shell am force-stop "$P"; sleep 2
  local RL="" LF=""   # DIAG=1: the launcher's own pixels, read just before am start, and what had focus just before that screencap (sb_proof uses RL only if LF is the launcher)
  if [ "${DIAG:-0}" = 1 ]; then
    LF=$(A shell "rm -f /data/local/tmp/sbl.raw; dumpsys window | grep -m1 mCurrentFocus; screencap /data/local/tmp/sbl.raw" 2>/dev/null | tr -d '\r' | grep -m1 'mCurrentFocus' | sed 's/^ *//')
    A pull /data/local/tmp/sbl.raw "$T/sbl.raw" >/dev/null 2>&1; RL=$($SBR "$T/sbl.raw" "$OUT/shots/$1-launcher.png"); rm -f "$T/sbl.raw"
    echo "$(stamp) $1 F-SB-PROOF before am start: $RL; on top just before it: ${LF:-none}"
  fi
  A shell "rm -f /data/local/tmp/sb*.raw /data/local/tmp/sbt.txt /data/local/tmp/sbw.txt /data/local/tmp/sbx.txt; am start -n $P/com.burrowsoft.piggybow.MainActivity >/dev/null 2>&1 & $DG i=0; $D0 while [ \$i -lt 8 ]; do cut -d' ' -f1 /proc/uptime >> /data/local/tmp/sbt.txt; screencap /data/local/tmp/sb\$i.raw; i=\$((i+1)); done; sleep 1.4; cut -d' ' -f1 /proc/uptime >> /data/local/tmp/sbt.txt; screencap /data/local/tmp/sb8.raw" >/dev/null 2>&1
  A pull /data/local/tmp/sbt.txt "$T/sbt-$1.txt" >/dev/null 2>&1; t0=$(head -1 "$T/sbt-$1.txt" | tr -d '\r')
  [ "${DIAG:-0}" = 1 ] && cp "$T/sbt-$1.txt" "$OUT/$1-frame-stamps.txt" 2>/dev/null   # F-SB-PROOF: the raw stamps (uptime) beside the dumps
  for i in 0 1 2 3 4 5 6 7 8; do
    A pull "/data/local/tmp/sb$i.raw" "$T/sb.raw" >/dev/null 2>&1
    f=""; [ "$i" = 0 ] && f="$OUT/shots/$1-first.png"; [ "$i" = 8 ] && f="$OUT/shots/$1-3s.png"
    r=$($SBR "$T/sb.raw" $f); [ "$i" = 0 ] && R0=$r; t=$(sed -n "$((i + 1))p" "$T/sbt-$1.txt" | tr -d '\r')
    SEQ="$SEQ+$(awk -v a="$t0" -v b="$t" 'BEGIN { printf "%.2f", b - a }')s ${r} ; "
  done
  rm -f "$T/sb.raw"; echo "$(stamp) $1: $SEQ"
  if [ "${DIAG:-0}" = 1 ]; then
    sleep 1; A pull /data/local/tmp/sbw.txt "$OUT/$1-diag.txt" >/dev/null 2>&1
    DT=$(head -1 "$OUT/$1-diag.txt" 2>/dev/null | tr -d '\r')
    echo "$(stamp) $1 F-SB-2 at +$(awk -v a="$t0" -v b="${DT:-0}" 'BEGIN { printf "%.2f", b - a }')s after the burst began: $(tail -n +2 "$OUT/$1-diag.txt" 2>/dev/null | tr -d '\r' | sed 's/^ *//' | tr '\n' '|' | cut -c1-600)"
    local W0="$OUT/$1-frame0-bracket.txt"   # written in the burst's own line, so it's complete once the burst returns
    A pull /data/local/tmp/sbx.txt "$W0" >/dev/null 2>&1
    echo "$(stamp) $1 F-SB-PROOF frame 0: $(bash "$HERE/sb_proof.sh" --bracket "$W0" "$t0" "$P" "$R0")"
  fi
  A shell dumpsys window windows 2>/dev/null | tr -d '\r' | awk -v p="$P" 'index($0, "Window{") && index($0, p) { on = 1 } on && /APPEARANCE|mAppearance|LIGHT_STATUS/ { print; n++ } on && n > 3 { exit }' > "$OUT/$1-window.txt"
}
verdict(){ # verdict <row> <want cream|ink> <what>: from SEQ
  local want=$2 bad=0 lead=0 seen=0 flip=0 last="" note="" fr bg ic fl app=0 skip=0
  IFS=';' read -r -a FR <<<"$SEQ"
  for fr in "${FR[@]}"; do
    fr=$(printf '%s' "$fr" | sed 's/^ *//; s/ *$//'); [ -n "$fr" ] || continue
    bg=$(printf '%s' "$fr" | grep -oE 'bg=[a-z]+' | cut -d= -f2); ic=$(printf '%s' "$fr" | grep -oE 'icons=[a-z]+' | cut -d= -f2)
    fl=$(printf "%s" "$fr" | grep -oE "flat=[a-z]+" | cut -d= -f2)
    # before the app's first flat frame, a frame that isn't flat is the launcher (its wallpaper), not the app
    if [ $app = 0 ] && [ "$fl" = no ]; then skip=$((skip + 1)); continue; fi; app=1
    [ "$bg" = other ] && continue
    { [ "$bg" = cream ] && [ "$ic" != dark ]; } || { [ "$bg" = ink ] && [ "$ic" != white ]; } && bad=$((bad + 1))
    if [ "$bg" = "$want" ]; then seen=1; elif [ $seen = 0 ]; then lead=$((lead + 1)); else flip=1; fi
    last=$bg
  done
  [ $lead -gt 0 ] && note=" (the first $lead frame(s) the phone's: Android's preview)"
  [ $skip -gt 0 ] && note="$note (the first $skip frame(s) the launcher, before the app's window: not counted)"
  if [ $bad = 0 ] && [ "$last" = "$want" ] && [ $lead -le 1 ] && [ $flip = 0 ]; then row "$1" PASS "$3: every frame's icons read; from the start, the $want background stays$note (frames: $SEQ; shots $1-first, $1-3s)"
  else row "$1" FAIL "$3: frames with icons that don't read: $bad; frames before the app's $want: $lead; back to the other after it: $flip; at +3 s: $last (frames: $SEQ; shots $1-first, $1-3s)"; fi
}

# --- set-up: a fresh start, to Home
if ! MF_NAME=150s-228 mf flows/pb1/150s_home.yaml; then row SB-0 FAIL "the start (flow 150s)"; exit 1; fi

# SB_ONLY=12 (a release pass's C-S1): SB1 and SB2 (three starts) only, then stop
if [ "${SB_ONLY:-}" = 12 ]; then
  phone no
  app dark sb1 && { cold SB1; verdict SB1 ink "phone light, app Dark"; } || row SB1 FAIL "flow 228a (Dark)"
  phone yes
  app light sb2 && { cold SB2; verdict SB2 cream "phone dark, app Light"; cold SB2b; verdict SB2b cream "phone dark, app Light (again)"; cold SB2c; verdict SB2c cream "phone dark, app Light (a third time)"; } || row SB2 FAIL "flow 228a (Light)"
  exit 0
fi

# the phone light
phone no
app system sb5 && { cold SB5; verdict SB5 cream "phone light, app System"; } || row SB5 FAIL "flow 228a (System)"
app light sb3 && { cold SB3; verdict SB3 cream "phone light, app Light"; } || row SB3 FAIL "flow 228a (Light)"
app dark sb1 && { cold SB1; verdict SB1 ink "phone light, app Dark"; } || row SB1 FAIL "flow 228a (Dark)"
# SB8: Delete all my data hands it back to the phone
if MF_NAME=186d-sb8 mf flows/pb1/186d_delete.yaml; then cold SB8; verdict SB8 cream "after SB1 (phone light, app Dark): Delete all my data, then a cold start: the phone's"
else row SB8 FAIL "flow 186d (Delete all my data)"; fi
# SB7: Light, then Dark in Me, then the cold start
if app light sb7l && cold SB7-pre && app dark sb7d; then cold SB7; verdict SB7 ink "phone light, app Light then Dark in Me, then a cold start"
else row SB7 FAIL "flows 228a (Light, then Dark)"; fi

# the phone dark
phone yes
app system sb6 && { cold SB6; verdict SB6 ink "phone dark, app System"; } || row SB6 FAIL "flow 228a (System)"
app dark sb4 && { cold SB4; verdict SB4 ink "phone dark, app Dark"; } || row SB4 FAIL "flow 228a (Dark)"
# SB2 three times (a race at the first frame was seen on one start in four)
app light sb2 && { DIAG=1 cold SB2; verdict SB2 cream "phone dark, app Light"; DIAG=1 cold SB2b; verdict SB2b cream "phone dark, app Light (again)"; DIAG=1 cold SB2c; verdict SB2c cream "phone dark, app Light (a third time)"; } || row SB2 FAIL "flow 228a (Light)"

# SB9: the widget stays the phone's (phone dark, app Light)
place_widget(){ local b a; b=$(A shell dumpsys appwidget | tr -d '\r' | grep -c "ComponentInfo{$P/")
  MF_NAME=205p-sb9 mf flows/pb1/205p_widget_picker.yaml || return 1
  A shell input draganddrop 540 1180 540 1000 2500; sleep 3; a=$(A shell dumpsys appwidget | tr -d '\r' | grep -c "ComponentInfo{$P/")
  echo "$(stamp) widgets bound: $b → $a"; [ "$a" -gt "$b" ]; }
A shell input keyevent KEYCODE_HOME; sleep 2
if place_widget; then
  A shell input keyevent KEYCODE_BACK; sleep 1; A shell input keyevent KEYCODE_HOME; sleep 3
  dump sb9-home; A exec-out screencap > "$T/sb9.raw"; perl "$HERE/sb_read.pl" "$T/sb9.raw" "$OUT/shots/SB9-home.png" >/dev/null
  WB=$(grep -oE '<node [^>]*resource-id="[^"]*:id/widget_root"[^>]*>' "$OUT/sb9-home.xml" | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1 | grep -oE '[0-9]+' | tr '\n' ' ')
  if [ -n "$WB" ]; then
    set -- $WB; WL=$(perl -e 'my ($f,$x,$y)=@ARGV; open(my $h,"<:raw",$f) or die; local $/; my $d=<$h>; my ($w,$hh)=unpack("V V",substr($d,0,8)); my $o=length($d)-$w*$hh*4; my ($r,$g,$b)=unpack("C3",substr($d,$o+($y*$w+$x)*4,3)); printf "%d", 0.299*$r+0.587*$g+0.114*$b' "$T/sb9.raw" $(( $1 + 30 )) $(( ($2 + $4) / 2 )))
    echo "$(stamp) SB9 the widget at [$1,$2][$3,$4], its background's luma near the left edge: $WL"
    if [ "$WL" -lt 100 ]; then row SB9 PASS "phone dark, app Light: the home-screen widget is the phone's (dark; luma $WL; shot SB9-home)"
    else row SB9 FAIL "phone dark, app Light: the widget's background reads light (luma $WL; shot SB9-home): not the phone's"; fi
  else row SB9 FAIL "the widget placed, but no widget_root in the home screen's dump (sb9-home.xml)"; fi
else row SB9 FAIL "the widget couldn't be placed (flow 205p and the drag)"; fi
rm -f "$T/sb9.raw"
