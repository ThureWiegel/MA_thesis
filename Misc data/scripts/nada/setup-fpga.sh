#!/usr/bin/env bash

# Expected to be called from the root of the NADA project

#   check if this is running as root
if [[ "$EUID" -ne 0 ]] ; then
    echo "need root privileges for this"
    exit 1
fi
set -e
project="$(pwd)"

cd /sys/bus/pci


devices_to_be_removed=()
for device in "$@"; do
    if [ -d "$device" ]; then
        devices_to_be_removed+=("$device")
    fi
done

for device in "${devices_to_be_removed[@]}"; do
    echo 1 > "$device/remove"
done

ALL_THERE=0
ITERATION=0

#   sometimes devices take a little longer to come back
#   loop and rescan for a few seconds until everything is back
while [[ "$ALL_THERE" -ne 1 ]] ; do

    echo 1 > rescan
    ALL_THERE=1

    for device in "$@"; do
        if [ ! -d "$device" ]; then
            ALL_THERE=0
            echo "$device not found, rescanning..."
        fi
    done

    ITERATION=$(expr $ITERATION + 1)
    if [[ "$ITERATION" -eq 5 ]] ; then
        echo "too many iterations, stoping rescan =/"
        exit 1;
    fi

    if [[ "$ALL_THERE" -ne 1 ]] ; then
        sleep 1
    fi
done

cd "$project"

rmmod esgFpga || true # Ignore if module is already loaded
insmod esg_cmdctrl_lib/esg_fpga_driver/driver/esgFpga.ko
