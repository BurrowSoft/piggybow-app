#!/usr/bin/env python3
# From `aapt2 dump xmltree --file AndroidManifest.xml <apk>`: one sorted line
# per activity, activity-alias, service, provider and receiver
#   <kind> <name> enabled=<v> exported=<v> [authorities=<v>]
# then "queries:" and each element under <queries> with its attributes, and
# "permissions:" with each uses-permission. Values not set read "-".
import re
import sys

KINDS = {"activity", "activity-alias", "service", "provider", "receiver"}
elems = []  # [indent, tag, {attr: value}]
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    m = re.match(r"^(\s*)E: (\S+)", line)
    if m:
        elems.append([len(m.group(1)), m.group(2), {}])
        continue
    m = re.match(r'^\s*A: (\S*?)(?:\(0x[0-9a-f]+\))?=(?:"([^"]*)"|(\S+))', line)
    if m and elems:
        key = m.group(1).rsplit(":", 1)[-1]
        elems[-1][2][key] = m.group(2) if m.group(2) is not None else m.group(3)

components, queries, perms = [], [], []
q_indent = None
for indent, tag, a in elems:
    if q_indent is not None and indent <= q_indent:
        q_indent = None
    if tag == "queries":
        q_indent = indent
        continue
    if q_indent is not None:
        queries.append("  " + tag + " " + " ".join(f"{k}={v}" for k, v in sorted(a.items())))
        continue
    if tag in KINDS:
        line = f"{tag} {a.get('name', '?')} enabled={a.get('enabled', '-')} exported={a.get('exported', '-')}"
        if tag == "provider":
            line += f" authorities={a.get('authorities', '-')}"
        components.append(line)
    if tag in ("uses-permission", "uses-permission-sdk-23"):
        perms.append("  " + a.get("name", "?"))

print("\n".join(sorted(components)))
print("queries:")
print("\n".join(queries) if queries else "  (none)")
print("permissions:")
print("\n".join(sorted(perms)) if perms else "  (none)")
