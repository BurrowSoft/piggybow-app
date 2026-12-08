#!/usr/bin/env bash
# #259 (F-BACK-MULTI: a page with two ways in says where its back goes).
# kind=plus-owned (Categories and + New need Plus), zone UTC, upgrade_from =
# a master sha before #259: that APK is BM-0's control, built in the same job.
#   BM-0  master's APK: Categories → + New and Me → Currency have no round
#         back (category-edit-back, currency-back): the plain arrow. Else STOP.
#   BM-1  the head: Categories → + New: the round back category-edit-back
#         reads "Back to Categories" in the accessibility tree (a dump); tapped,
#         Categories shows and the page is gone
#   BM-2  Categories → a category ("Coffee runs", made in the row): the same
#   BM-3  Me → Currency: currency-back reads "Back to Me"; tapped, Me (its
#         me-currency row) shows and the picker is gone
#   BM-4  the Add sheet → + category: no category-edit-back, the plain "Back"
#         arrow; tapped, the sheet shows again, at the add-cat-add it
#         was scrolled to (add-amount is above the fold there: run 48166543287)
#   BM-5  the Add sheet → the currency chip: no currency-back, the plain
#         arrow; tapped, the sheet shows again
#   BM-6  onboarding → change currency: no currency-back, the plain arrow;
#         tapped, onboarding (onb-start) shows again
# Each label is read from a uiautomator dump of the open page (dump_in.pl:
# the texts and content-descs inside the id's bounds), never from a flow alone.
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){ RC=$?
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit_want 7   # BM-0..BM-6
}
trap cleanup EXIT
DIN="perl $(dirname "$0")/dump_in.pl"

# bm_dump <name>: a uiautomator dump to $OUT/<name>.xml, up to 3 tries; 1 if
# none holds a node.
bm_dump(){ local k
  for k in 1 2 3; do
    rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/bm.xml >/dev/null 2>&1
    A pull /sdcard/bm.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/bm.xml
    grep -q "<node " "$OUT/$1.xml" 2>/dev/null && return 0; sleep 2
  done; return 1; }
# plain_arrow <name>: a node whose content-desc or text is "Back" exactly.
plain_arrow(){ grep -qE '(content-desc|text)="Back"' "$OUT/$1.xml"; }

# round_ok <dump> <id> <want>: prints "" when the id is in the dump and reads
# <want>, and no plain arrow is there; else the problems.
round_ok(){ local r
  bm_dump "$1" || { echo " no dump;"; return; }
  r=$($DIN "$OUT/$1.xml" "$2" text); echo "$(stamp) $1: $2 reads '$r'" >&2
  case "$r" in *"$3"*) ;; NOID) echo " no $2 in the dump;"; return ;; *) echo " $2 reads '$r', not '$3';" ;; esac
  plain_arrow "$1" && echo " a plain 'Back' arrow too;"
}
# plain_ok <dump> <round id>: "" when the round id is absent and the plain
# arrow is there.
plain_ok(){ local r
  bm_dump "$1" || { echo " no dump;"; return; }
  r=$($DIN "$OUT/$1.xml" "$2" text); echo "$(stamp) $1: $2 → '$r'" >&2
  [ "$r" = NOID ] || echo " $2 is there ('$r');"
  plain_arrow "$1" || echo " no plain 'Back' arrow;"
}

if [ -z "${UPGRADE_APK:-}" ]; then
  echo "$(stamp) no upgrade_from in this run: no master APK for BM-0's control. STOP"
  row BM-0 FAIL "no upgrade_from: the control can't run, so no row does"; exit 1
fi
install_verify || exit $?   # master's APK on (UPGRADE_APK)

bm0=""
if MF_NAME=bm0-cat mf flows/pb1/bm_to_cat_new.yaml; then bm0="$bm0$(plain_ok bm0-cat category-edit-back)"; else bm0="$bm0 Categories → + New (flow bm_to_cat_new);"; fi
if MF_NAME=bm0-cur mf flows/pb1/bm_to_me_currency.yaml; then bm0="$bm0$(plain_ok bm0-cur currency-back)"; else bm0="$bm0 Me → Currency (flow bm_to_me_currency);"; fi
if [ -z "$bm0" ]; then
  row BM-0 PASS "master's APK: Categories → + New and Me → Currency show the plain 'Back' arrow, no category-edit-back / currency-back (dumps bm0-cat, bm0-cur): the control sees the old back"
else
  row BM-0 FAIL "master's APK:$bm0 STOP, no other row"; exit 1
fi
upgrade_to_head || { echo "$(stamp) the head's APK didn't go on: STOP"; exit 8; }

# BM-1, then BM-2 from the Categories it returns to
bm1=""; back1=no
if MF_NAME=bm1-open mf flows/pb1/bm_to_cat_new.yaml; then
  bm1="$(round_ok bm1 category-edit-back 'Back to Categories')"
  if MF_NAME=bm1-back mf flows/pb1/bm_round_back.yaml -e BACK_ID=category-edit-back -e SCREEN=categories-screen -e FROM=category-edit-screen; then back1=yes
  else bm1="$bm1 the back didn't return to Categories (flow bm_round_back);"; fi
else bm1=" Categories → + New (flow bm_to_cat_new);"; fi
if [ -z "$bm1" ]; then row BM-1 PASS "Categories → + New: category-edit-back reads 'Back to Categories', no plain arrow (dump bm1); tapped: categories-screen, the page gone (shot bm-cat-new)"
else row BM-1 FAIL "$bm1"; fi

bm2=""
if [ "$back1" = yes ] && MF_NAME=bm2-open mf flows/pb1/bm_to_cat_edit.yaml; then
  bm2="$(round_ok bm2 category-edit-back 'Back to Categories')"
  MF_NAME=bm2-back mf flows/pb1/bm_round_back.yaml -e BACK_ID=category-edit-back -e SCREEN=categories-screen -e FROM=category-edit-screen \
    || bm2="$bm2 the back didn't return to Categories (flow bm_round_back);"
else bm2=" not on Categories with 'Coffee runs' open (BM-1's back, or flow bm_to_cat_edit);"; fi
if [ -z "$bm2" ]; then row BM-2 PASS "Categories → 'Coffee runs' (made here): category-edit-back reads 'Back to Categories', no plain arrow (dump bm2); tapped: categories-screen, the page gone (shot bm-cat-edit)"
else row BM-2 FAIL "$bm2"; fi

bm3=""
if MF_NAME=bm3-open mf flows/pb1/bm_to_me_currency.yaml; then
  bm3="$(round_ok bm3 currency-back 'Back to Me')"
  MF_NAME=bm3-back mf flows/pb1/bm_round_back.yaml -e BACK_ID=currency-back -e SCREEN=me-currency -e FROM=currency-screen \
    || bm3="$bm3 the back didn't return to Me (flow bm_round_back);"
else bm3=" Me → Currency (flow bm_to_me_currency);"; fi
if [ -z "$bm3" ]; then row BM-3 PASS "Me → Currency: currency-back reads 'Back to Me', no plain arrow (dump bm3); tapped: Me's currency row, the picker gone (shot bm-me-currency)"
else row BM-3 FAIL "$bm3"; fi

plain_row(){ # plain_row <row> <open flow> <round id> <screen after> <page id> <what>
  local r=""
  if MF_NAME="$1-open" mf "flows/pb1/$2"; then
    r="$(plain_ok "$1" "$3")"
    MF_NAME="$1-back" mf flows/pb1/bm_plain_back.yaml -e SCREEN="$4" -e FROM="$5" \
      || r="$r the arrow didn't return to $4 (flow bm_plain_back);"
  else r=" $6 (flow $2);"; fi
  if [ -z "$r" ]; then row "$1" PASS "$6: the plain 'Back' arrow, no $3 (dump $1); tapped: $4 again, the page gone"
  else row "$1" FAIL "$6:$r"; fi
}
plain_row BM-4 bm_add_cat.yaml category-edit-back add-cat-add category-edit-screen "the Add sheet → + category"
plain_row BM-5 bm_add_currency.yaml currency-back add-amount currency-screen "the Add sheet → the currency chip"
plain_row BM-6 bm_onb_currency.yaml currency-back onb-start currency-screen "onboarding → change currency"
