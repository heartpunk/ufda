#!/usr/bin/env bash
# Build type information only. Run in an unpacked source snapshot with the
# indicated generated headers in build/. No symbols are linked into the guest.
set -eu
compiler=/nix/store/ifybrwbk9v444cbc1nw2w40l7dfkxpjd-gcc-wrapper-16.2.0/bin/g++
case "$1" in
  simrv)
    "$compiler" -c -x c++ -std=c++23 -O1 -g -fno-eliminate-unused-debug-types -femit-class-debug-always -fPIC -fno-optimize-sibling-calls \
      -DSIMRV_DRAM_SIZE_MB=256 -DSIMRV_HAS_BOOST=1 -DSIMRV_XLEN=64 -DNDEBUG \
      -Isrc/include -Ibuild/generated -isystem /nix/store/5i7vgkz1x2xb4r5nqvjqxzhzmbzv5jhn-boost-1.91.0-dev/include \
      -o layout.o - <<'CPP'
#include "src/src/core/MachineRuntime.hpp"
simrv::core::Machine *machine_layout;
simrv::core::CPU *cpu_layout;
CPP
    ;;
  spike)
    "$compiler" -c -x c++ -std=c++2a -O1 -g -fno-eliminate-unused-debug-types -femit-class-debug-always -fPIC -fno-inline-functions -fno-optimize-sibling-calls \
      -Ibuild -Isrc -Isrc/riscv -Isrc/fesvr -Isrc/softfloat -Isrc/fdt \
      -o layout.o - <<'CPP'
#include "sim.h"
sim_t *machine_layout;
processor_t *cpu_layout;
epc_csr_t *epc_layout;
tvec_csr_t *tvec_layout;
cause_csr_t *cause_layout;
CPP
    ;;
  *) exit 2 ;;
esac
