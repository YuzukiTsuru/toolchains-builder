#!/usr/bin/env bash
# XuanTie GNU toolchain V3.4.1 — riscv64 glibc, rv64gc/lp64d, multilib.
set -euo pipefail

TOOLCHAIN_NAME=xuantie64-linux-glibc-v3.4.1
XUANTIE_LINE=v3
XUANTIE_VERSION=3.4.1
MAKE_TARGET=linux
TARGET_KIND=linux-gnu
ARCH=rv64gc
ABI=lp64d
TUNE=rocket
XLEN=64
MULTILIB=1

# shellcheck source=common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
