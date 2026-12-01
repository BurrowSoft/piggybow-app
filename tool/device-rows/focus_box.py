#!/usr/bin/env python3
# The add sheet from a uiautomator dump: focus_box.py <xml> <density dpi>
# Prints one line:
#   focused=<id> chip=x1,y1,x2,y2 list_bottom=Y submit_top=Y margin_px=M
#   clear=0|1 note_y=Y
# chip: add-feel-worth. list_bottom: the bottom of the scrolling node that
# holds the chip (where the pinned bar starts). clear: the chip's bottom plus
# 8 dp sits at or above both the list's bottom and Add's top. note_y: add-note's
# top, a reference for "nothing scrolled".
import re
import sys

x = open(sys.argv[1], encoding="utf-8").read()
dpi = int(sys.argv[2])
margin = round(8 * dpi / 160)
nodes = []
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    rid = re.search(r'resource-id="([^"]*)"', n)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    nodes.append((rid.group(1) if rid else "", tuple(map(int, b.groups())) if b else None,
                  'focused="true"' in n, 'scrollable="true"' in n))

def by_id(i):
    return next((bb for r, bb, _, _ in nodes if r == i), None)

chip = by_id("add-feel-worth")
submit = by_id("add-submit")
note = by_id("add-note")
focused = next((r for r, _, f, _ in nodes if f and r), "none")
lists = [bb for _, bb, _, s in nodes if s and bb and chip and bb[1] <= chip[1] and bb[3] >= chip[1]]
list_bottom = min((bb[3] for bb in lists), default=None)
clear = 0
if chip and submit and list_bottom is not None:
    clear = int(chip[3] + margin <= list_bottom + 1 and chip[3] + margin <= submit[1] + 1)
fmt = lambda bb: ",".join(map(str, bb)) if bb else "none"
print(f"focused={focused} chip={fmt(chip)} list_bottom={list_bottom} submit_top={submit[1] if submit else None} margin_px={margin} clear={clear} note_y={note[1] if note else None}")
