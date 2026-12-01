#!/usr/bin/env bash
# #150 (snack bars float above the + instead of lifting it), kind=debug,
# zone UTC. Places are read from the accessibility dump (snack_pos.py): the +
# (home-add or tl-add), the tab bar's top, and the snack's text nodes.
#   FS-1  "Added" after a spend on Home floats above the + and the tab bar;
#         the + stays where it was (its bounds before = during)
#   FS-2  "Added" (no action) goes by itself within 15 s
#   FS-3  "Added again for today" with Undo on Timeline floats above the +
#         and the tab bar, the + where it was
#   FS-3b left alone, it goes by itself (no screen reader on this driver;
#         staying for TalkBack is the phone's P8 row)
#   FS-3u Add again, then Undo at once: only the copy goes (the row count)
#   FS-4  a swipe down closes that snack within 1 s
#   FS-5  the round-up offer, en, text x1: "Added." on its own line, then
#         "Round up and save $0.60 toward Bike?"; above the + and the tab bar
#   FS-6  the same at text x2
#   FS-7  the same in German: "Hinzugefügt." on its own line, then
#         "Aufrunden und … für Bike sparen?"
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  A shell settings put system font_scale 1.0 >/dev/null 2>&1
  A shell cmd locale set-app-locales "$P" --locales en-US >/dev/null 2>&1
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

dump(){ # dump <tag>: the UI to $OUT/<tag>.xml
  A shell uiautomator dump /sdcard/150.xml >/dev/null 2>&1
  A pull /sdcard/150.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/150.xml
}
pos(){ python3 "$HERE/snack_pos.py" "$OUT/$1.xml" "$2" "$3" 2>&1; }
fab_of(){ printf '%s' "$1" | sed -n 's/^fab=\([0-9,]*\) .*/\1/p'; }
rows_n(){ grep -oE 'resource-id="tl-row-[^"]*"' "$OUT/$1.xml" 2>/dev/null | wc -l | tr -d ' '; }
has(){ printf '%s' "$1" | grep -q "$2"; }

# FS-1, FS-2
if mf flows/pb1/150s_home.yaml; then
  dump fs1-before; P0=$(pos fs1-before home-add 'NOMATCH^'); F0=$(fab_of "$P0")
  echo "$(stamp) FS-1 before: $P0"
  if MF_NAME=150a-added mf flows/pb1/150a_add.yaml -e AMOUNT=12 -e TAG=added; then
    dump fs1-during; P1=$(pos fs1-during home-add '^(Added|Hinzugefügt)$'); F1=$(fab_of "$P1")
    echo "$(stamp) FS-1 during: $P1"
    if has "$P1" "snack=none"; then
      row FS-1 INFO "'Added' was gone before the dump; its place is in shot 150-added (+ before: $F0)"
    elif [ -n "$F0" ] && [ "$F0" = "$F1" ] && has "$P1" "above_fab=1" && has "$P1" "above_tabs=1"; then
      row FS-1 PASS "'Added' floats above the + and the tab bar; the + stays at $F0: $P1"
    else
      row FS-1 FAIL "'Added': the + before $F0, during $F1: $P1"
    fi
    if mf flows/pb1/150g_gone.yaml; then row FS-2 PASS "'Added' (no action) went by itself within 15 s"; else row FS-2 FAIL "'Added' still up after 15 s (shot in flow 150g's log)"; fi
  else
    row FS-1 FAIL "flow 150a (a spend from Home)"; row FS-2 FAIL "not reached"
  fi
else
  row FS-1 FAIL "flow 150s (the start)"; row FS-2 FAIL "not reached"
fi

# FS-3, FS-4
if mf flows/pb1/150t_timeline.yaml; then
  dump fs3-before; PT0=$(pos fs3-before tl-add 'NOMATCH^'); FT0=$(fab_of "$PT0"); N0=$(rows_n fs3-before)
  echo "$(stamp) FS-3 before: $PT0; rows $N0"
  if mf flows/pb1/150u1_again.yaml; then
    dump fs3-during; PT1=$(pos fs3-during tl-add 'Added again for today'); FT1=$(fab_of "$PT1")
    echo "$(stamp) FS-3 during: $PT1"
    if [ -n "$FT0" ] && [ "$FT0" = "$FT1" ] && has "$PT1" "above_fab=1" && has "$PT1" "above_tabs=1"; then
      row FS-3 PASS "'Added again for today' (with Undo) floats above the + and the tab bar; the + stays at $FT0: $PT1"
    else
      row FS-3 FAIL "the + before $FT0, during $FT1: $PT1"
    fi
    # FS-3b: left alone, it goes (this driver runs with no screen reader, so
    # accessibleNavigation is off; staying for TalkBack is the phone's P8 row)
    if mf flows/pb1/150u4_closes.yaml; then row FS-3b PASS "left alone, the Add-again snack went by itself within 10 s"; else row FS-3b FAIL "the Add-again snack still up after 10 s with no screen reader"; fi
    # FS-3u: Undo from the floating snack removes only its copy
    dump fs3u-before; NU0=$(rows_n fs3u-before)
    if mf flows/pb1/150u2_stays_undo.yaml; then
      dump fs3u-after; NU1=$(rows_n fs3u-after); echo "$(stamp) FS-3u rows: $NU0 before Add again + Undo, $NU1 after"
      if [ "$NU1" = "$NU0" ]; then row FS-3u PASS "Add again, then Undo at once from the floating snack: $NU1 rows, as before (shot 150-after-undo)"; else row FS-3u FAIL "rows $NU0 → $NU1 after Add again + Undo"; fi
    else
      row FS-3u FAIL "flow 150u2 (Add again + Undo; the step is in its log)"
    fi
    if mf flows/pb1/150u3_swipe.yaml; then row FS-4 PASS "a swipe down closed the Add-again snack within 1 s, well before its own close (shot 150-swiped)"; else row FS-4 FAIL "flow 150u3 (the swipe down; the step is in its log)"; fi
  else
    row FS-3 FAIL "flow 150u1 (Add again)"; row FS-4 FAIL "not reached"
  fi
else
  row FS-3 FAIL "flow 150t (Timeline)"; row FS-4 FAIL "not reached"
fi

offer_row(){ # offer_row <row> <tag> <lead> <question regex>
  dump "$1"; local p; p=$(pos "$1" home-add '(Added|Hinzugefügt)\.|Round up and save|Aufrunden und')
  echo "$(stamp) $1: $p"
  if has "$p" "above_fab=1" && has "$p" "above_tabs=1" && has "$p" "ownline=1" && printf '%s' "$p" | grep -qE "$4"; then
    row "$1" PASS "the offer ($2): '$3' on its own line, then the question; above the + and the tab bar (shot 150-offer-$2): $p"
  else
    row "$1" FAIL "the offer ($2): $p (shot 150-offer-$2)"
  fi
}

# FS-5: en, x1 (the journal from above, no goal yet)
if MF_NAME=150r-en mf flows/pb1/150r_offer.yaml -e TAG=en -e AMOUNT=12.40; then
  offer_row FS-5 en "Added." 'Round up and save \$0\.60 toward Bike\?'
else
  row FS-5 FAIL "flow 150r in English (the step is in its log)"
fi

# FS-6: en, x2, a fresh start (onboarding at 1.0: its Continue is off-screen
# at 2.0, as in group-a-x2), then x2
A shell settings put system font_scale 1.0
if MF_NAME=150s-x2 mf flows/pb1/150s_home.yaml && { A shell settings put system font_scale 2.0; sleep 3; true; } \
   && MF_NAME=150r-en-x2 mf flows/pb1/150r_offer.yaml -e TAG=en-x2 -e AMOUNT=12.40; then
  offer_row FS-6 en-x2 "Added." 'Round up and save \$0\.60 toward Bike\?'
else
  row FS-6 FAIL "flows 150s/150r at text x2 (the step is in their logs)"
fi
A shell settings put system font_scale 1.0; sleep 2

# FS-7: German (cleared, then the per-app language, then the first start)
A shell pm clear "$P" >/dev/null 2>&1
A shell cmd locale set-app-locales "$P" --locales de-DE
if MF_NAME=150s-de mf flows/pb1/150s_keep_locale.yaml && MF_NAME=150r-de mf flows/pb1/150r_offer.yaml -e TAG=de -e AMOUNT=12,40; then
  offer_row FS-7 de "Hinzugefügt." 'Aufrunden und .* für Bike sparen\?'
else
  row FS-7 FAIL "flows 150s/150r in German (the step is in their logs)"
fi
