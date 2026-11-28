#!/usr/bin/env bash
# R1 on a store build that ships Back up and Restore: r1-net.sh unchanged,
# with flow 95b (a backup to the share sheet, Restore's screen) run right
# after 95a, inside the same before/after bytes reading and its control.
# Dispatch with kind=prod-release, rows=r1-net-backup.
R1_BACKUP=1 exec bash "$(dirname "$0")/r1-net.sh"
