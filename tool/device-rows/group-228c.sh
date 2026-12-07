#!/usr/bin/env bash
# A release pass's C-S1: group-228.sh's SB1 (phone light, app Dark) and SB2
# (phone dark, app Light, three cold starts) only. Android's own splash window
# before the app's code runs (SB3's first frame) isn't claimed.
SB_ONLY=12 exec bash "$(dirname "$0")/group-228.sh" "$@"
