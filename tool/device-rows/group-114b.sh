#!/usr/bin/env bash
# #114's RA-2t (the reminder's own tap) and RA-2l (the lock first) alone: the
# whole group (group-114.sh) runs past one job's 60 minutes (run 46800661944
# reached RA-2c). RA-1 in five languages, RA-2w and RA-2c: that run.
RA_PART=2tl exec bash "$(dirname "$0")/group-114.sh"
