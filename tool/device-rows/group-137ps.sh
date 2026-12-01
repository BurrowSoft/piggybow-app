#!/usr/bin/env bash
# #137 (receipt photos: the store, no UI yet) on the CI emulator, staging
# debug (run-as), zone UTC. The photos live in the app's files/receipt_photos.
# With no UI to add one yet, the rows plant files there with run-as:
#   PS-1  after the first start, files/receipt_photos is there and empty
#   PS-2  the start's sweep: with the app stopped, a .jpg with a valid photo id
#         that no entry names, a half-written .jpg.part, another file and a
#         folder are planted (listed: the control); after a start, all gone
#   PS-3  Delete everything: a photo planted while the app runs (listed: the
#         control) is gone after Me → Delete everything
. "$(dirname "$0")/lib.sh"
guard_emulator
cleanup(){
  echo "$(stamp) END: $PASSES pass, $FAILS fail"
  rows_exit
}
trap cleanup EXIT
install_verify || exit $?

D=files/receipt_photos
ID1=3f2b8c1e-5a7d-4e2f-9b1c-0d4e6f8a2b3c
ID2=7c1d2e3f-4a5b-4c6d-8e7f-9a0b1c2d3e4f
ls_photos(){ A shell run-as "$P" ls -la "$D" 2>&1 | tr -d '\r'; }
is_dir(){ [ "$(A shell run-as "$P" ls -d "$D" 2>/dev/null | tr -d '\r')" = "$D" ]; }
dir_txt(){ if is_dir; then echo "there"; else echo "not there"; fi; }
count(){ A shell run-as "$P" ls -A "$D" 2>/dev/null | tr -d '\r' | grep -c . ; }
listed(){ [ "$(A shell run-as "$P" ls "$D/$1" 2>/dev/null | tr -d '\r')" = "$D/$1" ]; }

# PS-1
if ! mf flows/pb1/99_to_home.yaml; then
  row PS-1 FAIL "setup: onboarding to Home"
  exit 1
fi
echo "$(stamp) files/: $(A shell run-as "$P" ls -A files 2>&1 | tr -d '\r' | tr '\n' ' ')"
N=$(count)
if is_dir && [ "$N" = 0 ]; then
  row PS-1 PASS "after the first start, files/receipt_photos is there, empty"
else
  row PS-1 FAIL "files/receipt_photos: $(dir_txt), $N entries"
fi

# PS-2
A shell am force-stop "$P"; sleep 1
A shell run-as "$P" mkdir -p "$D/junk"
A shell run-as "$P" touch "$D/$ID1.jpg" "$D/$ID2.jpg.part" "$D/stray.txt" "$D/junk/inside.jpg"
echo "$(stamp) PS-2 planted, the app stopped:"; ls_photos
N=$(count)
if [ "$N" != 4 ]; then
  row PS-2 FAIL "the control: 4 planted entries expected, $N listed"
elif mf flows/pb1/137a_relaunch.yaml; then
  sleep 2
  echo "$(stamp) PS-2 after a start:"; ls_photos
  N=$(count)
  if is_dir && [ "$N" = 0 ]; then
    row PS-2 PASS "the start's sweep: $ID1.jpg (a valid id no entry names), a .jpg.part, stray.txt and junk/ planted (4 listed); after a start, the folder is there and empty"
  else
    row PS-2 FAIL "after a start, files/receipt_photos is $(dir_txt) with $N entries"
  fi
else
  row PS-2 FAIL "flow 137a (the start; the step is in its log)"
fi

# PS-3
A shell run-as "$P" mkdir -p "$D"
A shell run-as "$P" touch "$D/$ID1.jpg"
echo "$(stamp) PS-3 planted, the app running:"; ls_photos
if ! listed "$ID1.jpg"; then
  row PS-3 FAIL "the control: the planted photo isn't listed"
elif mf flows/pb1/137b_delete_everything.yaml; then
  sleep 2
  echo "$(stamp) PS-3 after Delete everything:"; ls_photos
  # wipe() deletes the folder itself; it comes back empty at the next start,
  # so either is right: absent, or there and empty
  N=$(count)
  if listed "$ID1.jpg"; then
    row PS-3 FAIL "Delete everything: the planted photo is still there"
  elif [ "$N" != 0 ]; then
    row PS-3 FAIL "Delete everything: the photo is gone, but the folder holds $N other entries"
  else
    row PS-3 PASS "Delete everything: the planted photo is gone; the folder is $(dir_txt) (absent or empty, both right)"
  fi
else
  row PS-3 FAIL "flow 137b (Delete everything; the step is in its log)"
fi
