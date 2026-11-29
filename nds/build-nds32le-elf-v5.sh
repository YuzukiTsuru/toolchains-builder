#!/usr/bin/env bash
# Andes GNU Toolchain 5.2.2 — riscv32 ELF/newlib, rv32imc + Andes extensions, ilp32.
set -euo pipefail

TOOLCHAIN_NAME=nds32le-elf-v5
TARGET=riscv32-elf
ARCH=rv32imcxandes
ABI=ilp32
CPU=andes-25-series
XLEN=32

# shellcheck source=common-elf.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common-elf.sh"
