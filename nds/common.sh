#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Shared build logic for the Andes (AndeStar V5) GNU toolchains.
#
# A per-configuration script next to this file sets:
#
#   TOOLCHAIN_NAME  output directory / artifact name
#   TARGET          GNU target triplet (riscv32-linux or riscv64-linux)
#   ARCH            -march value passed to binutils/GCC/glibc
#   ABI             -mabi value
#   CPU             -mtune value
#   XLEN            32 or 64, selects the lib<XLEN>/<ABI> sysroot directory
#
# and then sources this file.
#
# Optional environment variables:
#
#   NDS_BRANCH            nds-gnu-toolchain branch or tag
#                         (default: ast-v5_2_2-release-v5)
#   NDS_REPO_URL          source repository URL
#   NDS_SRC_DIR           source checkout (default: <repo>/.sources/nds-gnu-toolchain)
#   NDS_BUILD_ROOT        build tree (default: <repo>/build)
#   NDS_OUTPUT_DIR        install root (default: <repo>/output)
#   NDS_PREFIX            override the per-toolchain install prefix
#   NDS_MAKE_JOBS         parallel make jobs (default: CPU count)
#   NDS_KEEP_BUILD        0 removes each stage's build tree after install (default: 1)
#   NDS_CLEAN             1 removes the build tree and install prefix first (default: 0)
#   NDS_DOWNLOAD_PREREQ   auto|0|1, build static host GMP/MPFR/MPC
#                         (default: auto, i.e. only when system GMP/MPFR/MPC are absent)
#   NDS_HOST_DEPS_PREFIX  host GMP/MPFR/MPC prefix (default: <repo>/.sources/host-deps)
# ---------------------------------------------------------------------------
set -euo pipefail

NDS_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${NDS_SCRIPT_DIR}/.." && pwd)"

if [ -z "${TOOLCHAIN_NAME:-}" ] || [ -z "${TARGET:-}" ] || [ -z "${ARCH:-}" ] || \
   [ -z "${ABI:-}" ] || [ -z "${CPU:-}" ] || [ -z "${XLEN:-}" ]; then
  echo "error: the build script must set TOOLCHAIN_NAME, TARGET, ARCH, ABI, CPU and XLEN" >&2
  exit 1
fi

# shellcheck source=common-host.sh
source "${NDS_SCRIPT_DIR}/common-host.sh"

NDS_BRANCH="${NDS_BRANCH:-ast-v5_2_2-release-v5}"
NDS_REPO_URL="${NDS_REPO_URL:-https://github.com/andestech/nds-gnu-toolchain.git}"
NDS_SRC_DIR="$(abspath "${NDS_SRC_DIR:-${REPO_ROOT}/.sources/nds-gnu-toolchain}")"
NDS_BUILD_ROOT="$(abspath "${NDS_BUILD_ROOT:-${REPO_ROOT}/build}")"
NDS_OUTPUT_DIR="$(abspath "${NDS_OUTPUT_DIR:-${REPO_ROOT}/output}")"
NDS_MAKE_JOBS="${NDS_MAKE_JOBS:-$(nds_default_jobs)}"
NDS_KEEP_BUILD="${NDS_KEEP_BUILD:-1}"
NDS_CLEAN="${NDS_CLEAN:-0}"
NDS_DOWNLOAD_PREREQ="${NDS_DOWNLOAD_PREREQ:-auto}"

PREFIX="$(abspath "${NDS_PREFIX:-${NDS_OUTPUT_DIR}/${TOOLCHAIN_NAME}}")"
SYSROOT="${PREFIX}/sysroot"
BUILD_DIR="${NDS_BUILD_ROOT}/${TOOLCHAIN_NAME}"

GCC_SRC="${NDS_SRC_DIR}/gcc"
BINUTILS_SRC="${NDS_SRC_DIR}/binutils"
GDB_SRC="${NDS_SRC_DIR}/gdb"
GLIBC_SRC="${NDS_SRC_DIR}/glibc"
KERNEL_HDR_SRC="${NDS_SRC_DIR}/linux-headers"

log()  { printf '\n==> [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

require_tools() {
  local tool
  for tool in git make tar curl; do
    command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
  done
}

fetch_sources() {
  if [ -d "${NDS_SRC_DIR}/.git" ]; then
    log "Reusing sources at ${NDS_SRC_DIR}"
    local current_branch
    current_branch="$(git -C "${NDS_SRC_DIR}" rev-parse --abbrev-ref HEAD)"
    if [ "${current_branch}" != "${NDS_BRANCH}" ] && [ "${current_branch}" != "HEAD" ]; then
      warn "source checkout is on '${current_branch}', not '${NDS_BRANCH}'"
      warn "remove ${NDS_SRC_DIR} or set NDS_SRC_DIR to use another branch"
    fi
  else
    log "Cloning ${NDS_REPO_URL} (${NDS_BRANCH})"
    mkdir -p -- "$(dirname -- "${NDS_SRC_DIR}")"
    git clone --depth 1 --branch "${NDS_BRANCH}" "${NDS_REPO_URL}" "${NDS_SRC_DIR}"
  fi

  log "Updating submodules"
  git -C "${NDS_SRC_DIR}" submodule update --init --recursive --depth 1 --jobs 4

  local missing
  missing="$(git -C "${NDS_SRC_DIR}" submodule status | awk '$1 ~ /^-/ { print $2 }')"
  [ -z "${missing}" ] || die "submodules not initialized: ${missing}"

  log "Sources ready: $(git -C "${NDS_SRC_DIR}" rev-parse --short HEAD) on $(git -C "${NDS_SRC_DIR}" rev-parse --abbrev-ref HEAD)"
}

prepare_gcc_prerequisites() {
  nds_prepare_host_deps
}

prepare_dirs() {
  if [ "${NDS_CLEAN}" = 1 ]; then
    log "Removing previous build and install trees"
    rm -rf -- "${BUILD_DIR}" "${PREFIX}"
  fi
  mkdir -p -- "${BUILD_DIR}" "${NDS_OUTPUT_DIR}" "$(dirname -- "${PREFIX}")"
}

cleanup_stage() {
  if [ "${NDS_KEEP_BUILD}" != 1 ]; then
    rm -rf -- "$1"
  fi
}

build_binutils() {
  log "Stage 1/6: binutils"
  mkdir -p -- "${BUILD_DIR}/binutils"
  (
    cd "${BUILD_DIR}/binutils"
    "${BINUTILS_SRC}/configure" \
      ${NDS_HOST_ARGS[@]+"${NDS_HOST_ARGS[@]}"} \
      --target="${TARGET}" --prefix="${PREFIX}" --with-arch="${ARCH}" \
      --with-curses --disable-nls --disable-tui --with-python=no --with-lzma=no \
      --with-expat=yes --with-guile=no --enable-plugins --disable-werror \
      --with-system-zlib \
      --enable-deterministic-archives --disable-gdb --disable-sim \
      --with-sysroot="${SYSROOT}"
    make -j"${NDS_MAKE_JOBS}" all
    make install
  )
  cleanup_stage "${BUILD_DIR}/binutils"
}

install_linux_headers() {
  log "Stage 2/6: Linux UAPI headers"
  mkdir -p -- "${SYSROOT}/usr"
  cp -a -- "${KERNEL_HDR_SRC}/include" "${SYSROOT}/usr/"
}

build_bootstrap_gcc() {
  log "Stage 3/6: bootstrap GCC"
  mkdir -p -- "${BUILD_DIR}/bootstrap-gcc"
  (
    cd "${BUILD_DIR}/bootstrap-gcc"
    "${GCC_SRC}/configure" \
      ${NDS_HOST_ARGS[@]+"${NDS_HOST_ARGS[@]}"} \
      ${NDS_HOST_DEPS_GCC_ARGS[@]+"${NDS_HOST_DEPS_GCC_ARGS[@]}"} \
      --prefix="${PREFIX}" --with-arch="${ARCH}" --with-tune="${CPU}" --target="${TARGET}" \
      --disable-nls --enable-languages=c,c++ --enable-lto \
      --enable-gp-insn-relax-default=yes --with-system-zlib \
      --with-arch="${ARCH}" --with-abi="${ABI}" --disable-werror \
      --disable-multilib --enable-shared --enable-tls \
      --disable-libsanitizer --enable-checking=release \
      CFLAGS_FOR_TARGET="-O2 -g -mstrict-align" \
      CXXFLAGS_FOR_TARGET="-O2 -g -mstrict-align" \
      --without-headers --disable-shared --disable-threads \
      --disable-libatomic --disable-libmudflap --disable-libssp \
      --disable-libquadmath --disable-libgomp
    make -j"${NDS_MAKE_JOBS}" inhibit-libc=true all-gcc
    make inhibit-libc=true install-gcc
    make -j"${NDS_MAKE_JOBS}" inhibit-libc=true all-target-libgcc
    make inhibit-libc=true install-gcc install-target-libgcc
  )
  cleanup_stage "${BUILD_DIR}/bootstrap-gcc"
}

build_glibc() {
  log "Stage 4/6: glibc"
  mkdir -p -- "${BUILD_DIR}/glibc"
  (
    cd "${BUILD_DIR}/glibc"
    "${GLIBC_SRC}/configure" ${NDS_BUILD_ARGS[@]+"${NDS_BUILD_ARGS[@]}"} \
      --prefix=/usr --host="${TARGET}" \
      --prefix=/usr --disable-werror --enable-shared --enable-obsolete-rpc \
      --enable-kernel=3.0.0 --with-headers="${SYSROOT}/usr/include" \
      --with-arch="${ARCH}" --with-abi="${ABI}" \
      CC="${PREFIX}/bin/${TARGET}-gcc" CXX="${PREFIX}/bin/${TARGET}-g++" \
      CFLAGS="-O2 -g"
    make -j"${NDS_MAKE_JOBS}"
    make install install_root="${SYSROOT}"
  )
  cleanup_stage "${BUILD_DIR}/glibc"
}

build_final_gcc() {
  log "Stage 5/6: final GCC"
  mkdir -p -- "${BUILD_DIR}/final-gcc"
  (
    cd "${BUILD_DIR}/final-gcc"
    "${GCC_SRC}/configure" \
      ${NDS_HOST_ARGS[@]+"${NDS_HOST_ARGS[@]}"} \
      ${NDS_HOST_DEPS_GCC_ARGS[@]+"${NDS_HOST_DEPS_GCC_ARGS[@]}"} \
      --target="${TARGET}" --prefix="${PREFIX}" --with-tune="${CPU}" --target="${TARGET}" \
      --disable-nls --enable-languages=c,c++ --enable-lto \
      --enable-gp-insn-relax-default=yes --with-system-zlib \
      --with-arch="${ARCH}" --with-abi="${ABI}" --disable-werror \
      --disable-multilib --enable-shared --enable-tls \
      --with-sysroot="${SYSROOT}" \
      --enable-checking=release \
      CFLAGS_FOR_TARGET="-O2 -g -mstrict-align" \
      CXXFLAGS_FOR_TARGET="-O2 -g -mstrict-align"
    make -j"${NDS_MAKE_JOBS}" all
    make install
  )
  cleanup_stage "${BUILD_DIR}/final-gcc"
}

build_gdb() {
  log "Stage 6/6: GDB"
  mkdir -p -- "${BUILD_DIR}/gdb"
  (
    cd "${BUILD_DIR}/gdb"
    "${GDB_SRC}/configure" \
      ${NDS_HOST_ARGS[@]+"${NDS_HOST_ARGS[@]}"} \
      ${NDS_HOST_DEPS_GDB_ARGS[@]+"${NDS_HOST_DEPS_GDB_ARGS[@]}"} \
      --target="${TARGET}" --prefix="${PREFIX}" --with-arch="${ARCH}" \
      --with-curses --disable-nls --enable-tui --with-python=no \
      --with-lzma=no --with-expat=yes --with-guile=no \
      --with-system-zlib \
      --disable-werror --disable-sim \
      --disable-binutils --disable-ld --disable-gas --disable-gprof
    make -j"${NDS_MAKE_JOBS}" all
    make install
  )
  cleanup_stage "${BUILD_DIR}/gdb"
}

install_target_libs() {
  log "Installing target libraries into the sysroot"
  mkdir -p -- "${SYSROOT}/lib${XLEN}/${ABI}"
  cp -a -- "${PREFIX}/${TARGET}/lib/." "${SYSROOT}/lib${XLEN}/${ABI}/"
}

write_toolchain_info() {
  local glibc_version=""
  if [ -f "${GLIBC_SRC}/version.h" ]; then
    glibc_version="$(sed -n 's/^#define VERSION "\(.*\)"/\1/p' "${GLIBC_SRC}/version.h" | head -n 1)"
  fi

  {
    echo "toolchain: ${TOOLCHAIN_NAME}"
    echo "source: ${NDS_REPO_URL}"
    echo "branch: ${NDS_BRANCH}"
    echo "commit: $(git -C "${NDS_SRC_DIR}" rev-parse HEAD)"
    echo "target: ${TARGET}"
    echo "arch: ${ARCH}"
    echo "abi: ${ABI}"
    echo "cpu: ${CPU}"
    echo "libc: glibc${glibc_version:+ ${glibc_version}}"
    echo "built: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "host: $(uname -srm)"
  } > "${PREFIX}/toolchain-info.txt"
}

verify_toolchain() {
  log "Verifying toolchain"
  local gcc="${PREFIX}/bin/${TARGET}-gcc"
  local gxx="${PREFIX}/bin/${TARGET}-g++"
  local gdb="${PREFIX}/bin/${TARGET}-gdb"
  [ -x "${gcc}" ] || die "missing compiler: ${gcc}"
  [ -x "${gxx}" ] || die "missing compiler: ${gxx}"
  [ -x "${gdb}" ] || die "missing debugger: ${gdb}"

  "${gcc}" --version | head -n 1
  "${gdb}" --version | head -n 1
  log "gcc sysroot: $("${gcc}" -print-sysroot)"

  local tmpdir
  tmpdir="$(mktemp -d)"
  printf 'int main(void) { return 0; }\n' > "${tmpdir}/hello.c"
  "${gcc}" "${tmpdir}/hello.c" -o "${tmpdir}/hello"
  file "${tmpdir}/hello" || true

  cat > "${tmpdir}/hello.cc" <<'EOF'
#include <iostream>
int main() { std::cout << "hello" << std::endl; return 0; }
EOF
  "${gxx}" "${tmpdir}/hello.cc" -o "${tmpdir}/hello-cxx"
  file "${tmpdir}/hello-cxx" || true

  rm -rf -- "${tmpdir}"
}

main() {
  local started=${SECONDS}

  log "Building ${TOOLCHAIN_NAME}"
  log "  target=${TARGET}  arch=${ARCH}  abi=${ABI}  cpu=${CPU}"
  log "  source=${NDS_REPO_URL} (${NDS_BRANCH})"
  log "  prefix=${PREFIX}"
  log "  jobs=${NDS_MAKE_JOBS}"

  require_tools
  fetch_sources
  prepare_gcc_prerequisites
  prepare_dirs

  # Host GCC 15 defaults to C23, which turns readline's old signal handlers
  # into hard errors; binutils and GDB are happy with GNU C17.  Clang 16+
  # makes implicit function declarations an error in C99 and later, which
  # trips the older sources on macOS, so keep that diagnostic a warning.
  export CFLAGS="${CFLAGS:--O2 -std=gnu17} -Wno-error=implicit-function-declaration"
  if [ "$(uname -s)" = Darwin ]; then
    # Supply ssize_t and uint to host sources that assume Linux headers.
    export CFLAGS="${CFLAGS} -include ${NDS_SCRIPT_DIR}/compat/darwin.h"
    export CXXFLAGS="${CXXFLAGS:-} -include ${NDS_SCRIPT_DIR}/compat/darwin.h"
    # macOS declares strsignal as returning char *, while GCC's fallback
    # declaration uses const char *, which is a hard error in C++.  Tell
    # configure the declaration is present so system.h omits its own.
    export gcc_cv_have_decl_strsignal=yes
    export ac_cv_func_strsignal=yes
  fi
  if [ -x "${REPO_ROOT}/.sources/host-deps/bin/makeinfo" ]; then
    export PATH="${REPO_ROOT}/.sources/host-deps/bin:${PATH}"
  elif ! command -v makeinfo >/dev/null 2>&1; then
    warn "makeinfo not found; binutils/GDB documentation build may fail"
  fi

  export PATH="${PREFIX}/bin:${PATH}"

  build_binutils
  install_linux_headers
  build_bootstrap_gcc
  build_glibc
  build_final_gcc
  build_gdb
  install_target_libs
  write_toolchain_info
  verify_toolchain

  log "Done: ${TOOLCHAIN_NAME} in $((SECONDS - started))s"
  log "Toolchain: ${PREFIX}"
  if [ "${NDS_KEEP_BUILD}" = 1 ]; then
    log "Build tree: ${BUILD_DIR}"
  fi
}

main "$@"
