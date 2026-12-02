#!/usr/bin/env bash
# The low-RAM rows (group-lowram.sh) for the streamed backup and restore:
# LR-1m / LR-2m each step's peak rise over rest under 2x the backup file, on
# both measures; LR-3 / LR-4 the restore's cache copy gone after a restore and
# after Back out of Restore.
LR_TARGET=2 LR_CACHE=1 exec bash "$(dirname "$0")/group-lowram.sh"
