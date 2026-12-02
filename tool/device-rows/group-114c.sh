#!/usr/bin/env bash
# #114's RA-2w (warm), RA-2c (cold) and RA-2l (the lock first) alone, for a
# landing head whose master merge changed how sheets open (#166, #176);
# RA-1's texts and RA-2t are unchanged there (UX).
RA_PART=2wcl exec bash "$(dirname "$0")/group-114.sh"
