#!/usr/bin/env bash
# XuanTie GNU toolchain V2.10.2 — riscv64 glibc, rv64gc/lp64d, multilib.
set -euo pipefail

TOOLCHAIN_NAME=xuantie64-linux-glibc-v2.10.2
XUANTIE_LINE=v2
XUANTIE_VERSION=2.10.2
MAKE_TARGET=linux
TARGET_KIND=linux-gnu
ARCH=rv64gc
ABI=lp64d
TUNE=rocket
XLEN=64
MULTILIB=1

# shellcheck source=common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
