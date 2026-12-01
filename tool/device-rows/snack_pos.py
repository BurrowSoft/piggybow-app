#!/usr/bin/env python3
# A snack bar's place from a uiautomator dump: snack_pos.py <xml> <fab id> <snack regex>
# Prints one line:
#   fab=x1,y1,x2,y2 tabs_top=Y snack=x1,y1,x2,y2 above_fab=0|1 above_tabs=0|1
#   ownline=0|1|- texts=[…]
# The snack: the union of the app's nodes whose text or content-desc matches
# the regex. ownline: "Added." (or "Hinzugefügt.") ends a line of its own:
# a node of its own above the rest, or followed by a line break in one node.
import html
import re
import sys

xml_path, fab_id, rx = sys.argv[1], sys.argv[2], re.compile(sys.argv[3], re.S)
x = open(xml_path, encoding="utf-8").read()
nodes = []
for m in re.finditer(r"<node [^>]*>", x):
    n = m.group(0)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
    rid = re.search(r'resource-id="([^"]*)"', n)
    t = html.unescape(re.search(r' text="([^"]*)"', n).group(1))
    d = html.unescape(re.search(r'content-desc="([^"]*)"', n).group(1))
    nodes.append((rid.group(1) if rid else "", t or d, tuple(map(int, b.groups())) if b else None))

fab = next((bb for r, _, bb in nodes if r == fab_id), None)
tabs = [bb for r, _, bb in nodes if re.fullmatch(r"tab-(home|timeline|summary|me)", r)]
tabs_top = min(bb[1] for bb in tabs) if tabs else None
hits = [(txt, bb) for _, txt, bb in nodes if bb and txt and rx.search(txt)]
if hits:
    sx1 = min(bb[0] for _, bb in hits); sy1 = min(bb[1] for _, bb in hits)
    sx2 = max(bb[2] for _, bb in hits); sy2 = max(bb[3] for _, bb in hits)
    snack = (sx1, sy1, sx2, sy2)
else:
    snack = None

def fmt(bb):
    return ",".join(map(str, bb)) if bb else "none"

above_fab = int(bool(snack and fab and snack[3] <= fab[1] + 2))
above_tabs = int(bool(snack and tabs_top is not None and snack[3] <= tabs_top + 2))
lead = re.compile(r"^(Added|Hinzugefügt)\.$")
texts = [txt for txt, _ in hits]
own = "-"
if any(re.search(r"(Added|Hinzugefügt)\.", t) for t in texts):
    own = "0"
    if any(re.search(r"(Added|Hinzugefügt)\.[ \t]*\n", t) for t in texts):
        own = "1"
    sep = [bb for txt, bb in hits if lead.match(txt.strip())]
    rest = [bb for txt, bb in hits if not lead.match(txt.strip())]
    if sep and rest and max(b[3] for b in sep) <= min(b[1] for b in rest) + 2:
        own = "1"
print(f"fab={fmt(fab)} tabs_top={tabs_top} snack={fmt(snack)} above_fab={above_fab} above_tabs={above_tabs} ownline={own} texts={[t.replace(chr(10), ' / ') for t in texts]}")
