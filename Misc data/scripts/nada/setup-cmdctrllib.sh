#!/usr/bin/env bash
set -e

cd esg_cmdctrl_lib/esg_fpga_driver/driver
make
cd ../../..

cd esg_cmdctrl_lib/pyBindings
mkdir -p build
cd build
cmake .. -DESG_CMDCTRL_BACKEND=pcie
make
cp libcmdctrl_c.so ../../../python/libcmdctrl_pcie.so
cmake .. -DESG_CMDCTRL_BACKEND=network
make
cp libcmdctrl_c.so ../../../python/libcmdctrl_network.so
cd ../../..
