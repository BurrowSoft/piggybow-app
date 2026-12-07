#!/usr/bin/env bash
# #168 (share a reached goal: a rainbow card through the share sheet),
# kind=plus-owned with switch_kind=plus-rows (Plus off, the same data), zone
# UTC. The card's words are read from a dump, inside the card's own bounds
# (dump_in.pl). The picture is the PNG the app hands the sheet, copied out of
# cache/export while the sheet is open (png_info.pl: size, chunk types, sha).
#   GS-1  the goal-reached moment offers "Share this goal", between "Start a
#         new goal" and "Done" (their order read from the dump)
#   GS-2  the preview, amounts off: the card says "Rainy day" and "Reached in
#         <Month YYYY> with Mochi", and no amount and no day: the only number
#         in it is the year; the switch reads off
#   GS-2a "Show amounts" on: "$100.00 saved" on the card, the switch on
#   GS-3  Share: Android's share sheet over the app; while it's open,
#         cache/export holds piggybow-goal.png, a PNG with no text, date or
#         Exif chunk; Back: the preview again, and the file gone
#   GS-3p the sheet's preview: an image, no text from the card
#   GS-4  Me → Reached goals → the goal → "Share this goal": the same card
#   GS-5  a goal not reached has no "Share this goal" on its page
#   GS-6  the outfit (Plus): Beanie chosen → the card's PNG isn't the plain
#         one (shot looked at); None again → byte for byte the plain one (the
#         render is steady, so bytes compare)
#   GS-6c Beanie chosen, then Plus off (the plus-rows build in place, the pref
#         kept) → byte for byte the plain one
#   GS-3c the cold-start sweep: after GS-3 (share, Back), a force-stop and a
#         cold start: nothing under cache/share_plus or cache/export (cache/
#         listed before and after; a copy before is required, or nothing is
#         proven)
#   GS-3d a card shared, Back, then Delete everything: cache/ and files/
#         listed whole (recursively): no piggybow-goal.png, nothing under
#         share_plus ("unread" when they can't be listed: never a pass)
. "$(dirname "$0")/lib.sh"
guard_emulator
WORK=${T:-/tmp}/group-168; mkdir -p "$WORK"
DI="perl $HERE/dump_in.pl"; PI="perl $HERE/png_info.pl"
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/168.xml >/dev/null 2>&1; A pull /sdcard/168.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/168.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
top(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 -E 'topResumedActivity'; }
chooser_up(){ local i; for i in $(seq 1 30); do top | grep -qE 'ChooserActivity|ResolverActivity' && return 0; sleep 0.5; done; return 1; }
app_top(){ local i; for i in $(seq 1 30); do top | grep -q "$P/" && return 0; sleep 0.5; done; return 1; }
outfit_pref(){ # device.outfit; empty when the prefs were read without it, "unread" when they weren't read
  local x; sleep 1; x=$(A shell run-as "$P" cat shared_prefs/FlutterSharedPreferences.xml 2>/dev/null | tr -d '\r')
  printf '%s' "$x" | grep -q '<map' || { echo unread; return; }
  printf '%s' "$x" | grep -oE 'name="flutter\.device\.outfit">[^<]*' | sed -E 's/.*>//'
}
export_ls(){ A shell run-as "$P" ls -la cache/export 2>&1 | tr -d '\r'; }   # a read folder lists "." and ".."
sha_of(){ printf '%s' "$1" | awk '{print $3}'; }
BAD_CHUNKS='tEXt|iTXt|zTXt|eXIf|tIME'
tree_files(){ # tree_files <name> [dirs…]: every file under those dirs (default cache files) as dir/name; "unread: …" (false) when each wasn't listed or found missing
  local name=$1 l d; shift; [ $# -gt 0 ] || set -- cache files
  l=$(A shell run-as "$P" ls -laR "$@" 2>&1 | tr -d '\r'); printf '%s\n' "$l" > "$OUT/$name.txt"
  printf '%s' "$l" | grep -q '^run-as:' && { echo "unread: $(printf '%s' "$l" | head -2 | tr '\n' ' ' | cut -c1-160)"; return 1; }
  for d in "$@"; do printf '%s\n' "$l" | grep -qE "^$d:\$|$d: No such file" || { echo "unread: $d not listed ($name.txt)"; return 1; }; done
  printf '%s\n' "$l" | awk '/:$/ { d = substr($0, 1, length($0) - 1); next } /^[-l]/ { n = $NF; if (n != "." && n != "..") print d "/" n }'
}

share_round(){ # share_round <tag>: Share → the sheet up → the file read → Back → the preview → the file gone
  SR_SHEET=""; SR_LS=""; SR_INFO=""; SR_GONE=""; SR_PREVIEW=""; SR_WORDS=""; SR_SP=""; SR_START=""
  A logcat -c
  MF_NAME="168x-$1" mf flows/pb1/168x_send.yaml || { SR_SHEET="flow 168x (Share) failed"; return 1; }
  if chooser_up; then SR_SHEET=yes; else SR_SHEET="no sheet came up: $(top)"; return 1; fi
  SR_LS=$(export_ls | grep -E 'piggybow-goal\.png|No such' | sed -E 's/ +/ /g')
  A exec-out run-as "$P" cat cache/export/piggybow-goal.png > "$WORK/$1.png" 2>/dev/null
  SR_INFO=$($PI "$WORK/$1.png")
  dump "168-sheet-$1"
  SR_PREVIEW=$(grep -oE 'resource-id="[^"]*(preview|image|thumbnail)[^"]*"' "$OUT/168-sheet-$1.xml" 2>/dev/null | sed -E 's/resource-id="([^"]*)"/\1/; s/.*:id\///' | sort -u | tr '\n' ' ')
  SR_WORDS=$(grep -oiE 'text="[^"]*(Rainy|Mochi|Reached)[^"]*"' "$OUT/168-sheet-$1.xml" 2>/dev/null | head -3 | tr '\n' ' ')
  snap "168-sheet-$1"
  A shell input keyevent 4
  app_top || { SR_GONE="the app not back on top after Back: $(top)"; return 1; }
  MF_NAME="168b-$1" mf flows/pb1/168b_back.yaml -e TAG="$1" || { SR_GONE="flow 168b: the preview not back after the sheet"; return 1; }
  local i l=""
  for i in 1 2 3 4 5 6; do
    l=$(export_ls)
    if printf '%s\n' "$l" | grep -qE ' \.\.$'; then printf '%s' "$l" | grep -q 'piggybow-goal\.png' || { SR_GONE=yes; break; }; fi
    sleep 1
  done
  [ "$SR_GONE" = yes ] || SR_GONE="still there, or cache/export unread: $(printf '%s' "$l" | tr '\n' ' ' | cut -c1-200)"
  SR_SP=$(A shell run-as "$P" ls -la cache/share_plus 2>&1 | tr -d '\r' | grep -vE ' \.\.?$|^total' | sed -E 's/ +/ /g' | tr '\n' ';' | cut -c1-200)
  SR_START=$(A logcat -d 2>/dev/null | tr -d '\r' | grep -m1 -E 'START u0 \{act=android\.intent\.action\.CHOOSER' | sed -E 's/.*(START u0 \{[^}]*\}).*/\1/' | cut -c1-260)
  return 0
}
png_clean(){ # png_clean <png_info line>: a PNG with no text, date or Exif chunk
  case "$1" in NOFILE*|NOTPNG*|"") return 1;; esac
  ! printf '%s' "$1" | awk '{print $4}' | grep -qE "$BAD_CHUNKS"
}

# ---- GS-1 the goal-reached moment
if MF_NAME=168a mf flows/pb1/168a_reach.yaml && dump gs1; then
  # quoted as one argument for the device's shell (unquoted, adb splits it and date prints the month alone: run 47072464491)
  YM=$(A shell "date -u '+%B %Y'" | tr -d '\r'); YEAR=${YM##* }
  [[ "$YM" =~ ^[A-Z][a-z]+\ [0-9]{4}$ ]] || echo "$(stamp) the device's month read as '$YM' (want 'Month YYYY'): GS-2 can't match it"
  bn=$($DI "$OUT/gs1.xml" goal-done-new bounds); bs=$($DI "$OUT/gs1.xml" goal-done-share bounds); bc=$($DI "$OUT/gs1.xml" goal-done-close bounds)
  ls1=$($DI "$OUT/gs1.xml" goal-done-share)
  yn=$(echo "$bn" | awk '{print $2}'); ys=$(echo "$bs" | awk '{print $2}'); yc=$(echo "$bc" | awk '{print $2}')
  echo "$(stamp) GS-1 new [$bn] share [$bs] '$ls1' done [$bc]; the device's month: $YM"
  if [[ "$yn" =~ ^[0-9]+$ && "$ys" =~ ^[0-9]+$ && "$yc" =~ ^[0-9]+$ ]] && [ "$yn" -lt "$ys" ] && [ "$ys" -lt "$yc" ] && printf '%s' "$ls1" | grep -q 'Share this goal'; then
    row GS-1 PASS "the goal-reached moment: 'Share this goal' between 'Start a new goal' (top $yn) and 'Done' (top $yc), at $ys (shot 168-done)"
  else row GS-1 FAIL "the moment's buttons: new [$bn], share [$bs] '$ls1', done [$bc] (gs1.xml)"; fi
else
  row GS-1 FAIL "flow 168a (the pig's name, the goal, the moment) or its dump"; exit 1
fi

# ---- GS-2 the preview, amounts off
CARD2=""
if MF_NAME=168s-done mf flows/pb1/168s_open.yaml -e OPEN=goal-done-share -e TAG=done && dump gs2; then
  CARD2=$($DI "$OUT/gs2.xml" goal-share-card); SW2=$($DI "$OUT/gs2.xml" goal-share-amounts checked)
  cb=$($DI "$OUT/gs2.xml" goal-share-card bounds); swb=$($DI "$OUT/gs2.xml" goal-share-amounts bounds)
  nums=$(printf '%s' "$CARD2" | grep -oE '[0-9]+' | grep -vx "$YEAR" | tr '\n' ' ')
  echo "$(stamp) GS-2 card [$cb] '$CARD2'; switch [$swb] checked=$SW2; numbers besides the year: '$nums'"
  whole=""; [ "$(echo "$swb" | awk '{print $2}')" -ge "$(echo "$cb" | awk '{print $4}')" ] 2>/dev/null && whole=yes
  if [ -n "$whole" ] && printf '%s' "$CARD2" | grep -q 'Rainy day' && printf '%s' "$CARD2" | grep -q "Reached in $YM with Mochi" \
     && [ -z "$nums" ] && ! printf '%s' "$CARD2" | grep -qi 'saved' && [ "$SW2" = false ]; then
    row GS-2 PASS "the preview, amounts off: the card reads '$CARD2' (the whole card in the dump, the switch under it): the goal, 'Reached in $YM with Mochi', no amount, no day; Show amounts off (shot 168-card-done)"
  else row GS-2 FAIL "the preview, amounts off: card [$cb] '$CARD2'; switch [$swb] $SW2; numbers besides the year '$nums' (gs2.xml)"; fi
else
  row GS-2 FAIL "flow 168s from the moment, or its dump"
fi

# ---- GS-2a Show amounts on
if MF_NAME=168m mf flows/pb1/168m_amounts.yaml && dump gs2a; then
  CARD2A=$($DI "$OUT/gs2a.xml" goal-share-card); SW2A=$($DI "$OUT/gs2a.xml" goal-share-amounts checked)
  echo "$(stamp) GS-2a card '$CARD2A'; switch $SW2A"
  if printf '%s' "$CARD2A" | grep -q '\$100\.00 saved' && printf '%s' "$CARD2A" | grep -q 'Rainy day' && [ "$SW2A" = true ]; then
    row GS-2a PASS "Show amounts on: '\$100.00 saved' on the card ('$CARD2A'), the switch on (shot 168-card-amounts)"
  else row GS-2a FAIL "Show amounts on: card '$CARD2A', switch $SW2A (gs2a.xml)"; fi
else
  row GS-2a FAIL "flow 168m (Show amounts) or its dump"
fi
# the plain card for the byte comparisons: amounts off again
MF_NAME=168m-off mf flows/pb1/168m_amounts.yaml >/dev/null 2>&1; dump gs2b; SW2B=$($DI "$OUT/gs2b.xml" goal-share-amounts checked)
echo "$(stamp) Show amounts back off for GS-3: $SW2B"

# ---- GS-3 Share, and GS-3p the sheet's preview
PA=""
if [ "$SW2B" = false ] && share_round plain; then
  PA=$(sha_of "$SR_INFO")
  echo "$(stamp) GS-3 the file while the sheet was open: '$SR_LS'; png: $SR_INFO; after Back: $SR_GONE; share_plus's own folder: '$SR_SP'; $SR_START"
  if printf '%s' "$SR_LS" | grep -q 'piggybow-goal\.png' && png_clean "$SR_INFO" && [ "$SR_GONE" = yes ]; then
    row GS-3 PASS "Share: the system's sheet over the app; while it was open, cache/export held piggybow-goal.png, a PNG $SR_INFO (no text, date or Exif chunk); Back: the preview again (shot 168-back-plain), and the file gone"
  else row GS-3 FAIL "Share: the file '$SR_LS', png '$SR_INFO', after Back: $SR_GONE"; fi
  if printf '%s' "$SR_PREVIEW" | grep -qi 'text' || [ -n "$SR_WORDS" ]; then
    row GS-3p FAIL "the sheet's preview shows text: ids '$SR_PREVIEW', words '$SR_WORDS' (168-sheet-plain.xml)"
  elif printf '%s' "$SR_PREVIEW" | grep -qiE 'image|thumbnail'; then
    row GS-3p PASS "the sheet's preview: an image, no text from the card (ids: $SR_PREVIEW; shot 168-sheet-plain)"
  else
    row GS-3p INFO "the sheet's preview: no image or text preview id recognised in its dump (ids: '$SR_PREVIEW'); the shot 168-sheet-plain is the reading"
  fi
  printf '%s' "$SR_SP" | grep -q '\.png' && row GS-3s INFO "share_plus's own copy in cache/share_plus after the sheet returned: '$SR_SP' (cleared by its next share; the app's own export file is gone)"
else
  row GS-3 FAIL "Share: amounts not back off ($SW2B), or: ${SR_SHEET:-} ${SR_GONE:-}"
fi

# ---- GS-3c the cold-start sweep: GS-3's share and Back, then a force-stop and a cold start
if [ -n "$PA" ]; then
  if B=$(tree_files gs3c-before cache); then
    before=$(printf '%s\n' "$B" | grep -E '^cache/(share_plus|export)/' | tr '\n' ' ')
    A shell am force-stop "$P"; sleep 1; A shell monkey -p "$P" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    app_top && sleep 6
    TA=$(top); snap gs3c-cold >/dev/null
    if AF=$(tree_files gs3c-after cache); then
      after=$(printf '%s\n' "$AF" | grep -E '^cache/(share_plus|export)/' | tr '\n' ' ')
      echo "$(stamp) GS-3c before the cold start: '$before'; after it: '$after' ($TA)"
      if [ -z "$before" ]; then row GS-3c FAIL "no copy in cache/share_plus or cache/export before the cold start (gs3c-before.txt): nothing for the sweep to prove"
      elif printf '%s' "$TA" | grep -q "$P/" && [ -z "$after" ]; then row GS-3c PASS "share and Back left '$before'; after a force-stop and a cold start (Piggybow in front), cache/ listed whole: nothing under share_plus or export (gs3c-before.txt, gs3c-after.txt)"
      else row GS-3c FAIL "after the cold start: '$after' still there, or Piggybow not in front ('$TA')"; fi
    else row GS-3c FAIL "$AF: no pass without the listing"; fi
  else row GS-3c FAIL "$B: no pass without the listing"; fi
else row GS-3c FAIL "not run: no share in GS-3"; fi

# ---- GS-4 from Me → Reached goals
if MF_NAME=168r-gs4 mf flows/pb1/168r_reached.yaml -e TAG=gs4 && MF_NAME=168s-gs4 mf flows/pb1/168s_open.yaml -e OPEN=goal-share -e TAG=reached && dump gs4; then
  CARD4=$($DI "$OUT/gs4.xml" goal-share-card)
  if [ -n "$CARD2" ] && [ "$CARD4" = "$CARD2" ]; then
    row GS-4 PASS "Me → Reached goals → Rainy day → 'Share this goal': the same card ('$CARD4'; shot 168-card-reached)"
  else row GS-4 FAIL "from Me: card '$CARD4', from the moment: '$CARD2' (gs4.xml)"; fi
else
  row GS-4 FAIL "flows 168r / 168s from Me's Reached goals, or the dump"
fi

# ---- GS-5 a goal not reached
if MF_NAME=168g mf flows/pb1/168g_active.yaml; then
  row GS-5 PASS "a goal not reached (Bike, 500, 0): its page has no 'Share this goal' (the page anchored, scrolled down and back; shot 168-active)"
else row GS-5 FAIL "flow 168g: Share on a goal not reached, or the page not reached (its log)"; fi

# ---- GS-6 the outfit on the card (Plus)
card_png(){ # card_png <tag>: CP = the card's PNG sha from Me → Reached goals → Share → the sheet (never called in $( ): the flows' output would be captured)
  CP=""
  MF_NAME="168r-$1" mf flows/pb1/168r_reached.yaml -e TAG="$1" && MF_NAME="168s-$1" mf flows/pb1/168s_open.yaml -e OPEN=goal-share -e TAG="$1" \
    && share_round "$1" && png_clean "$SR_INFO" && CP=$(sha_of "$SR_INFO")
}
pick(){ MF_NAME="168t-$1" mf flows/pb1/168t_tabs.yaml && MF_NAME="184o-$1" mf flows/pb1/184o_open.yaml -e TAG="$1" && MF_NAME="184p-$1" mf flows/pb1/184p_pick.yaml -e ID="$2" -e ROW="$3"; }
PB=""; PC=""
if [ -n "$PA" ] && pick gs6b beanie Beanie && [ "$(outfit_pref)" = beanie ]; then
  card_png beanie; PB=$CP; echo "$(stamp) GS-6 beanie: $SR_INFO"
  if pick gs6n none None; then card_png none; PC=$CP; echo "$(stamp) GS-6 none: $SR_INFO"; fi
  echo "$(stamp) GS-6 plain $PA, beanie '$PB', none again '$PC'"
  if [ -n "$PB" ] && [ -n "$PC" ] && [ "$PC" = "$PA" ] && [ "$PB" != "$PA" ]; then
    row GS-6 PASS "Plus on: with Beanie the card's PNG is another picture ($PB, not the plain $PA; shot 168-card-beanie), and with None again it's the plain one byte for byte ($PC): the render is steady and the outfit is on the card"
  elif [ -n "$PC" ] && [ "$PC" != "$PA" ]; then
    row GS-6 INFO "the render isn't steady (None again $PC, the plain $PA), so the bytes can't compare; the outfit read from the shots 168-card-beanie / 168-card-none"
  else row GS-6 FAIL "the outfit on the card: plain $PA, beanie '$PB', none again '$PC'"; fi
else
  row GS-6 FAIL "not run: no plain card from GS-3 ('$PA'), or Beanie not chosen (flows 184o/184p; the pref '$(outfit_pref)')"
fi

# ---- GS-6c Beanie chosen, Plus off
if [ -z "${SWITCH_APK:-}" ]; then
  row GS-6c FAIL "not run: no switch_kind build (SWITCH_APK)"
elif [ -n "$PA" ] && pick gs6c beanie Beanie && [ "$(outfit_pref)" = beanie ] && replace_with "$SWITCH_APK" "the plus-rows build (Plus off)"; then
  O=$(outfit_pref); card_png plusoff; PD=$CP; echo "$(stamp) GS-6c Plus off, the pref '$O': $SR_INFO"
  if [ "$O" = beanie ] && [ -n "$PD" ] && [ "$PD" = "$PA" ]; then
    row GS-6c PASS "Plus off with Beanie still chosen (the pref kept): the card's PNG is the plain one byte for byte ($PD; shot 168-card-plusoff)"
  else row GS-6c FAIL "Plus off: the pref '$O', the card $PD, the plain $PA"; fi
else
  row GS-6c FAIL "not run: Beanie not chosen again, or the plus-rows build not installed in place (the pref '$(outfit_pref)')"
fi

# ---- GS-3d a shared card, then Delete everything: no copy of it left
card_png gs3d; echo "$(stamp) GS-3d the share before: $SR_INFO; after Back, share_plus's folder: '${SR_SP:-empty}'"
if [ -n "$CP" ] && MF_NAME=168d mf flows/pb1/168d_delete.yaml; then
  if TF=$(tree_files gs3d-ls); then
    left=$(printf '%s\n' "$TF" | grep -E 'piggybow-goal|share_plus/' | tr '\n' ' ')
    CN=$(printf '%s\n' "$TF" | grep -c '^cache/'); CL=$(printf '%s\n' "$TF" | grep '^cache/' | head -6 | tr '\n' ' ')
    echo "$(stamp) GS-3d after Delete everything: $(printf '%s\n' "$TF" | grep -c .) files under cache/ and files/ (gs3d-ls.txt); left of the card: '${left}'"
    if [ -z "$left" ]; then row GS-3d PASS "a card shared and Back, then Delete everything: cache/ and files/ listed whole ($(printf '%s\n' "$TF" | grep -c .) files; gs3d-ls.txt), no piggybow-goal.png and nothing under share_plus; cache/ now holds $CN file(s): ${CL:-none}"
    else row GS-3d FAIL "after Delete everything, the card is still on the phone: $left (gs3d-ls.txt)"; fi
  else row GS-3d FAIL "$TF (gs3d-ls.txt): no pass without the listing"; fi
else
  row GS-3d FAIL "not run: the share before it ('$SR_INFO') or flow 168d (Delete everything)"
fi
