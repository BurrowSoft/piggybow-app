#!/usr/bin/env bash
# The low-RAM rows (group-lowram.sh) with the per-app heap limit lowered to
# 128 MB (dalvik.vm.heapgrowthlimit), the closest this CI emulator gets to a
# cheap phone (the image raises RAM below 2560 MB to 2560). Throwaway CI
# emulator only; never a real phone.
LR_HEAP=128m exec bash "$(dirname "$0")/group-lowram.sh"
