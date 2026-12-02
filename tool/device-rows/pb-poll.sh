#!/system/bin/sh
# Runs ON THE EMULATOR (pushed to /data/local/tmp by a row script).
# pb-poll.sh <samples> <offset>...: per sample, the uptime and the 3 bytes
# (R,G,B) at each byte offset of a raw screencap, one line per sample:
#   <uptime> <r,g,b> <r,g,b> ...
n=$1; shift
i=0
while [ $i -lt $n ]; do
  screencap /data/local/tmp/pb-p.raw
  t=$(cut -d' ' -f1 /proc/uptime)
  line="$t"
  for o in "$@"; do
    v=$(dd if=/data/local/tmp/pb-p.raw bs=1 skip=$o count=3 2>/dev/null | od -An -tu1)
    line="$line $(echo $v | tr ' ' ,)"
  done
  echo "$line"
  i=$((i+1))
done
rm -f /data/local/tmp/pb-p.raw
