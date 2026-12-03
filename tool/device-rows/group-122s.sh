#!/usr/bin/env bash
# The year-in-review card's shared file (F-SHARE-1, for the year card): any
# kind with the fixture routes (staging debug), zone Asia/Bangkok, the date
# set by root to 1 Dec 2026 (the year card's season), fixture YEAR_FULL.
# The share plugin keeps its own copy of a shared file in cache/share_plus
# until its next share; the app sweeps cache/share_plus and cache/export at
# every cold start, and Delete everything clears the whole cache.
#   GS-3y  Send: the system's sheet over the app; while it's open,
#          cache/export holds piggybow-2026.png; Back: the preview again, and
#          that file gone
#   GS-3ys (info) share_plus's own copy after Back
#   GS-3yc after the share and Back, a force-stop and a cold start: nothing
#          under cache/share_plus or cache/export (cache/ listed before and
#          after; a copy before is required, or nothing is proven)
#   GS-3yd a fresh share and Back, then Delete everything: cache/ and files/
#          listed whole: no piggybow-2026.png, nothing under share_plus
# A listing that can't be read is "unread", a FAIL, never a pass.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell settings put global auto_time 1 >/dev/null 2>&1
  A shell settings put global auto_time_zone 1 >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?
YF=piggybow-2026.png

day(){ # day <MMDD> <YYYY>: noon in UTC+7 on that day (05:00 UTC), zone Asia/Bangkok, by root (as group-122.sh)
  A root >/dev/null 2>&1 || { sleep 3; A wait-for-device; A root >/dev/null 2>&1; }
  sleep 3; A wait-for-device
  A shell settings put global auto_time 0
  A shell settings put global auto_time_zone 0
  A shell setprop persist.sys.timezone Asia/Bangkok
  A shell date -u "${1}0500${2}.00" >/dev/null
  A shell am force-stop "$P"
  sleep 20   # the clock jump stalls the launcher: let its ANR dialog come up now, where the launch subflow dismisses it
  echo "$(stamp) device: $(A shell date | tr -d '\r') | zone $(A shell getprop persist.sys.timezone | tr -d '\r')"
}
top(){ A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 -E 'topResumedActivity'; }
chooser_up(){ local i; for i in $(seq 1 60); do top | grep -qE 'ChooserActivity|ResolverActivity' && return 0; sleep 0.5; done; return 1; }
app_top(){ local i; for i in $(seq 1 30); do top | grep -q "$P/" && return 0; sleep 0.5; done; return 1; }
tree_files(){ # tree_files <name> [dirs…]: every file under those dirs (default cache files) as dir/name; "unread: …" (false) when each wasn't listed or found missing
  local name=$1 l d; shift; [ $# -gt 0 ] || set -- cache files
  l=$(A shell run-as "$P" ls -laR "$@" 2>&1 | tr -d '\r'); printf '%s\n' "$l" > "$OUT/$name.txt"
  printf '%s' "$l" | grep -q '^run-as:' && { echo "unread: $(printf '%s' "$l" | head -2 | tr '\n' ' ' | cut -c1-160)"; return 1; }
  for d in "$@"; do printf '%s\n' "$l" | grep -qE "^$d:\$|$d: No such file" || { echo "unread: $d not listed ($name.txt)"; return 1; }; done
  printf '%s\n' "$l" | awk '/:$/ { d = substr($0, 1, length($0) - 1); next } /^[-l]/ { n = $NF; if (n != "." && n != "..") print d "/" n }'
}
y_share(){ # y_share <tag>: Send → the sheet up → cache/export read → Back → the preview → the export file gone
  YS_SHEET=""; YS_DURING=""; YS_GONE=""; YS_SP=""
  MF_NAME="122x-$1" mf flows/pb1/122x_year_send.yaml || { YS_SHEET="flow 122x (Send) failed"; return 1; }
  chooser_up || { YS_SHEET="no sheet came up: $(top)"; return 1; }; YS_SHEET=yes
  YS_DURING=$(A shell run-as "$P" ls -la cache/export 2>&1 | tr -d '\r' | grep -E "$YF|No such" | sed -E 's/ +/ /g')
  snap "122y-sheet-$1" >/dev/null
  A shell input keyevent 4
  app_top || { YS_GONE="the app not back on top after Back: $(top)"; return 1; }
  MF_NAME="122y-$1" mf flows/pb1/122y_back.yaml -e TAG="$1" || { YS_GONE="flow 122y: the preview not back after the sheet"; return 1; }
  local i l=""
  for i in 1 2 3 4 5 6; do
    l=$(A shell run-as "$P" ls -la cache/export 2>&1 | tr -d '\r')
    if printf '%s\n' "$l" | grep -qE ' \.\.$'; then printf '%s' "$l" | grep -q "$YF" || { YS_GONE=yes; break; }; fi
    sleep 1
  done
  [ "$YS_GONE" = yes ] || YS_GONE="still there, or cache/export unread: $(printf '%s' "$l" | tr '\n' ' ' | cut -c1-200)"
  YS_SP=$(A shell run-as "$P" ls -la cache/share_plus 2>&1 | tr -d '\r' | grep -vE ' \.\.?$|^total' | sed -E 's/ +/ /g' | tr '\n' ';' | cut -c1-200)
  return 0
}

day 1201 2026

# GS-3y, GS-3ys
SHARED=""
if MF_NAME=122s-a mf flows/pb1/122s_year_open.yaml && y_share a; then
  echo "$(stamp) GS-3y while the sheet was open: '$YS_DURING'; after Back: $YS_GONE; share_plus's folder: '$YS_SP'"
  if printf '%s' "$YS_DURING" | grep -q "$YF" && [ "$YS_GONE" = yes ]; then
    row GS-3y PASS "the year card's Send: the system's sheet over the app; while it was open, cache/export held $YF ('$YS_DURING'); Back: the preview again (shot 122y-back-a), and the file gone"; SHARED=1
  else row GS-3y FAIL "the year card's file while the sheet was open '$YS_DURING'; after Back: $YS_GONE"; fi
  printf '%s' "$YS_SP" | grep -q '\.png' && row GS-3ys INFO "share_plus's own copy in cache/share_plus after the sheet returned: '$YS_SP'"
else
  row GS-3y FAIL "flow 122s (YEAR_FULL, the review, its share preview) or the sheet: ${YS_SHEET:-} ${YS_GONE:-}"
fi

# GS-3yc the cold-start sweep
if [ -n "$SHARED" ]; then
  if B=$(tree_files gs3yc-before cache); then
    before=$(printf '%s\n' "$B" | grep -E '^cache/(share_plus|export)/' | tr '\n' ' ')
    A shell am force-stop "$P"; sleep 1; A shell monkey -p "$P" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    app_top && sleep 6
    TA=$(top); snap gs3yc-cold >/dev/null
    if AF=$(tree_files gs3yc-after cache); then
      after=$(printf '%s\n' "$AF" | grep -E '^cache/(share_plus|export)/' | tr '\n' ' ')
      echo "$(stamp) GS-3yc before the cold start: '$before'; after it: '$after' ($TA)"
      if [ -z "$before" ]; then row GS-3yc FAIL "no copy in cache/share_plus or cache/export before the cold start (gs3yc-before.txt): nothing for the sweep to prove"
      elif printf '%s' "$TA" | grep -q "$P/" && [ -z "$after" ]; then row GS-3yc PASS "the year card shared and Back left '$before'; after a force-stop and a cold start (Piggybow in front), cache/ listed whole: nothing under share_plus or export (gs3yc-before.txt, gs3yc-after.txt)"
      else row GS-3yc FAIL "after the cold start: '$after' still there, or Piggybow not in front ('$TA')"; fi
    else row GS-3yc FAIL "$AF: no pass without the listing"; fi
  else row GS-3yc FAIL "$B: no pass without the listing"; fi
else row GS-3yc FAIL "not run: no share in GS-3y"; fi

# GS-3yd a fresh share, Back, Delete everything
if MF_NAME=122s-d mf flows/pb1/122s_year_open.yaml && y_share d; then
  echo "$(stamp) GS-3yd the share before: during '$YS_DURING', after Back $YS_GONE, share_plus '$YS_SP'"
  if MF_NAME=122z mf flows/pb1/122z_delete.yaml; then
    if TF=$(tree_files gs3yd-ls); then
      left=$(printf '%s\n' "$TF" | grep -E "$YF|share_plus/" | tr '\n' ' ')
      CN=$(printf '%s\n' "$TF" | grep -c '^cache/'); CL=$(printf '%s\n' "$TF" | grep '^cache/' | head -6 | tr '\n' ' ')
      echo "$(stamp) GS-3yd after Delete everything: $(printf '%s\n' "$TF" | grep -c .) files under cache/ and files/; left of the card: '$left'"
      if [ -z "$left" ]; then row GS-3yd PASS "the year card shared and Back (share_plus then: '${YS_SP:-empty}'), then Delete everything: cache/ and files/ listed whole (gs3yd-ls.txt), no $YF and nothing under share_plus; cache/ now holds $CN file(s): ${CL:-none}"
      else row GS-3yd FAIL "after Delete everything, the year card is still on the phone: $left (gs3yd-ls.txt)"; fi
    else row GS-3yd FAIL "$TF (gs3yd-ls.txt): no pass without the listing"; fi
  else row GS-3yd FAIL "flow 122z (Delete everything from the preview)"; fi
else row GS-3yd FAIL "not run: flow 122s again, or the share: ${YS_SHEET:-} ${YS_GONE:-}"; fi
