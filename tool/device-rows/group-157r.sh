#!/usr/bin/env bash
# #157's rows (YK-1, YK-2, YK-1k) with the keys as the hardware keyboard's own
# events: whether the first arrow after a tap is still used up (F-157-1).
KEYS=hw exec bash "$(dirname "$0")/group-157.sh"
