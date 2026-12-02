#!/usr/bin/env bash
# #198 on master, after it lands (F-TL-1: the Timeline search's ✕ was folded
# into the field's node; a post-landing check, not a gate), kind=debug.
#   TS-2  the search typed into tl-search-field by its id still works (flow 84a)
#   TS-1  with Timeline → Search open, tl-search-close is a node of its own:
#         clickable, content-desc "Close search", bounds apart from the
#         field's, and the field's node doesn't carry "Close search"; a tap on
#         it (by its node) closes the search, Search is back, the row too
# Can run alone or as a child of another group (bash group-198.sh).
. "$(dirname "$0")/lib.sh"
guard_emulator
# As a child (TS_CHILD=1), the parent has installed the build; the exit code
# still follows the row, for the parent to see
trap 'echo "$(stamp) END (group-198): $PASSES pass, $FAILS fail"; rows_exit' EXIT
[ -n "${TS_CHILD:-}" ] || install_verify || exit $?
dump(){ local k; for k in 1 2 3; do rm -f "$OUT/$1.xml"; A shell uiautomator dump /sdcard/198.xml >/dev/null 2>&1; A pull /sdcard/198.xml "$OUT/$1.xml" >/dev/null 2>&1; A shell rm -f /sdcard/198.xml; [ -s "$OUT/$1.xml" ] && return 0; sleep 2; done; return 1; }
node(){ grep -oE '<node [^>]*>' "$OUT/$1.xml" 2>/dev/null | grep -F "resource-id=\"$2\"" | head -1; }  # node <tag> <resource-id>: its <node …>
att(){ printf '%s' "$1" | grep -oE " $2=\"[^\"]*\"" | head -1 | sed -E "s/^ $2=\"(.*)\"\$/\1/"; }    # att <node> <attribute>

if MF_NAME=198o mf flows/pb1/198o_search_open.yaml && dump ts1-open; then
  CN=$(node ts1-open tl-search-close); FN=$(node ts1-open tl-search-field)
  echo "$(stamp) TS-1 the ✕:     ${CN:-none}"; echo "$(stamp) TS-1 the field: ${FN:-none}"
  W=""
  [ -n "$CN" ] || W="no tl-search-close node;"
  [ -z "$CN" ] || [ "$(att "$CN" clickable)" = true ] || W="$W the ✕ not clickable;"
  [ -z "$CN" ] || [ "$(att "$CN" content-desc)" = "Close search" ] || W="$W the ✕'s content-desc '$(att "$CN" content-desc)';"
  [ -z "$CN" ] || [ "$(att "$CN" bounds)" != "$(att "$FN" bounds)" ] || W="$W the ✕'s bounds = the field's;"
  case "$(att "$FN" content-desc) $(att "$FN" text)" in *"Close search"*) W="$W the field's node still carries 'Close search';" ;; esac
  if [ -z "$W" ] && MF_NAME=198c mf flows/pb1/198c_search_close.yaml; then
    row TS-1 PASS "tl-search-close its own node (clickable, 'Close search', bounds $(att "$CN" bounds); the field's $(att "$FN" bounds), without it); a tap on it closed the search, Search and the row back (shots 198-search-open, 198-search-closed)"
  elif [ -z "$W" ]; then row TS-1 FAIL "the ✕'s node is right, but its tap didn't close the search (flow 198c)"
  else row TS-1 FAIL "$W"; fi
else row TS-1 FAIL "Search didn't open (flow 198o), or no dump"; fi

# TS-2: tl-search-field is now a container round the text field (#198), so
# the search flow that types into it by id runs again: notes, a category, a
# Thai note, no match, Back (flow 84a)
if MF_NAME=84a-ts2 mf flows/pb1/84a_timeline_search.yaml; then
  row TS-2 PASS "typing into tl-search-field by its id as before: 'coffee', 'transport', a Thai note, no match, Back (flow 84a, shots 84-coffee, 84-thai)"
else row TS-2 FAIL "flow 84a (Timeline search typed by tl-search-field's id; the step is in its log)"; fi
