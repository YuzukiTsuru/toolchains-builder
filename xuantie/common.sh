#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Shared build logic for the XuanTie (XUANTIE-RV) GNU toolchains.
#
# These scripts do not re-implement the individual stages.  The XuanTie
# repository is a riscv-gnu-toolchain fork with its own configure/Makefile,
# so we check out its build system and the vendor submodule refs, then drive
# `make linux`, `make musl` or `make newlib`.
#
# A per-configuration script next to this file sets:
#
#   TOOLCHAIN_NAME  output directory / artifact name
#   XUANTIE_LINE    v3 (xuantie-gnu-toolchain-v3) or v2 (xuantie-gnu-toolchain)
#   XUANTIE_VERSION toolchain version, also baked into __THEAD_VERSION__
#   MAKE_TARGET     linux, musl or newlib
#   TARGET_KIND     linux-gnu, linux-musl or elf
#   ARCH            -march value
#   ABI             -mabi value
#   TUNE            -mtune value
#   XLEN            32 or 64
#   MULTILIB        1 to build the vendor multilib set (default), 0 for one lib
#
# and then sources this file.
#
# Optional environment variables:
#
#   XUANTIE_SYSTEM_REF    build-system ref in xuantie-gnu-toolchain
#                         (default: V3.0.1 for v3, V2.10.2 for v2)
#   XUANTIE_REPO_URL      xuantie-gnu-toolchain repository URL
#   XUANTIE_SRC_DIR       source checkout
#                         (default: <repo>/.sources/xuantie-gnu-toolchain-<line>)
#   XUANTIE_BUILD_ROOT    build tree (default: <repo>/build)
#   XUANTIE_OUTPUT_DIR    install root (default: <repo>/output)
#   XUANTIE_PREFIX        override the per-toolchain install prefix
#   XUANTIE_MAKE_JOBS     parallel make jobs (default: CPU count)
#   XUANTIE_KEEP_BUILD    0 removes the build tree after install (default: 1)
#   XUANTIE_CLEAN         1 removes the build tree and install prefix first (default: 0)
#   XUANTIE_DOWNLOAD_PREREQ
#                         auto|0|1, build host GMP/MPFR/MPC when the system
#                         headers are missing (default: auto)
#   XUANTIE_HOST_DEPS_PREFIX
#                         host GMP/MPFR/MPC prefix (default:
#                         <repo>/.sources/host-deps)
#   XUANTIE_GCC_REF       override the GCC submodule ref
#   XUANTIE_BINUTILS_REF  override the binutils submodule ref
#   XUANTIE_GDB_REF       override the GDB submodule ref (defaults to binutils)
#   XUANTIE_GLIBC_REF     override the glibc submodule ref
#   XUANTIE_NEWLIB_REF    override the newlib submodule ref
#   XUANTIE_MUSL_REF      override the musl submodule ref
#   XUANTIE_MUSL_URL      musl repository URL
#   XUANTIE_SKIP_FETCH    set to 1 to reuse an already prepared source tree
#                         (useful when building several configurations in
#                         parallel from one checkout)
#
# The defaults pin the V3.4.1 vendor snapshot (GCC 14.3.0 and binutils/gdb
# 2.42) on top of the V3.0.1 build system, and the V2.10.2 tag for the v2
# line.  The main xuantie-gnu-toolchain repository has not been updated past
# V3.0.1, while the submodule branches have moved on; the pinning lives here.
# ---------------------------------------------------------------------------
set -euo pipefail

XUANTIE_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${XUANTIE_SCRIPT_DIR}/.." && pwd)"

for var in TOOLCHAIN_NAME XUANTIE_LINE XUANTIE_VERSION MAKE_TARGET \
           TARGET_KIND ARCH ABI TUNE XLEN; do
  if [ -z "${!var:-}" ]; then
    echo "error: the build script must set ${var}" >&2
    exit 1
  fi
done
MULTILIB="${MULTILIB:-1}"

# Portable abspath: GNU realpath -m when available, lexical join otherwise.
abspath() {
  local resolved
  if resolved="$(realpath -m -- "$1" 2>/dev/null)"; then
    printf '%s\n' "${resolved}"
  else
    case "$1" in
      /*) printf '%s\n' "$1" ;;
      *) printf '%s/%s\n' "${PWD}" "$1" ;;
    esac
  fi
}

# Portable CPU count (nproc is Linux-only).
xuantie_default_jobs() {
  if command -v nproc >/dev/null 2>&1; then
    nproc
  elif command -v sysctl >/dev/null 2>&1; then
    sysctl -n hw.ncpu
  else
    getconf _NPROCESSORS_ONLN 2>/dev/null || printf '1\n'
  fi
}

XUANTIE_REPO_URL="${XUANTIE_REPO_URL:-https://github.com/XUANTIE-RV/xuantie-gnu-toolchain.git}"
XUANTIE_BUILD_ROOT="$(abspath "${XUANTIE_BUILD_ROOT:-${REPO_ROOT}/build}")"
XUANTIE_OUTPUT_DIR="$(abspath "${XUANTIE_OUTPUT_DIR:-${REPO_ROOT}/output}")"
XUANTIE_MAKE_JOBS="${XUANTIE_MAKE_JOBS:-$(xuantie_default_jobs)}"
XUANTIE_KEEP_BUILD="${XUANTIE_KEEP_BUILD:-1}"
XUANTIE_CLEAN="${XUANTIE_CLEAN:-0}"
XUANTIE_DOWNLOAD_PREREQ="${XUANTIE_DOWNLOAD_PREREQ:-auto}"
XUANTIE_HOST_DEPS_PREFIX="$(abspath "${XUANTIE_HOST_DEPS_PREFIX:-${REPO_ROOT}/.sources/host-deps}")"

case "${XUANTIE_LINE}" in
  v3)
    XUANTIE_SYSTEM_REF="${XUANTIE_SYSTEM_REF:-V3.0.1}"
    XUANTIE_SRC_DIR="$(abspath "${XUANTIE_SRC_DIR:-${REPO_ROOT}/.sources/xuantie-gnu-toolchain-v3}")"
    GCC_SUBDIR=gcc
    BINUTILS_SUBDIR=binutils
    GDB_SUBDIR=gdb
    GLIBC_SUBDIR=glibc
    NEWLIB_SUBDIR=newlib
    MUSL_SUBDIR=musl
    XUANTIE_GCC_REF="${XUANTIE_GCC_REF:-3f7b8eff597d822d53988fcbaf4eaab8043de4aa}"
    XUANTIE_BINUTILS_REF="${XUANTIE_BINUTILS_REF:-873ae823fe211768425a18bb7be20a34fd2fddb5}"
    XUANTIE_GDB_REF="${XUANTIE_GDB_REF:-${XUANTIE_BINUTILS_REF}}"
    XUANTIE_GLIBC_REF="${XUANTIE_GLIBC_REF:-29dd660835c54e1bbcf3d911693070354d8dae78}"
    XUANTIE_NEWLIB_REF="${XUANTIE_NEWLIB_REF:-3b9125b34482d5c0259b34262254178ab025cafb}"
    XUANTIE_MUSL_REF="${XUANTIE_MUSL_REF:-85e0e3519655220688e757b9d5bfd314923548bd}"
    ;;
  v2)
    XUANTIE_SYSTEM_REF="${XUANTIE_SYSTEM_REF:-V2.10.2}"
    XUANTIE_SRC_DIR="$(abspath "${XUANTIE_SRC_DIR:-${REPO_ROOT}/.sources/xuantie-gnu-toolchain-v2}")"
    GCC_SUBDIR=riscv-gcc
    BINUTILS_SUBDIR=riscv-binutils
    GDB_SUBDIR=riscv-gdb
    GLIBC_SUBDIR=riscv-glibc
    NEWLIB_SUBDIR=riscv-newlib
    MUSL_SUBDIR=riscv-musl
    XUANTIE_GCC_REF="${XUANTIE_GCC_REF:-f5a9b6323dfca0a3aa49ea67e58a21df14a8b81a}"
    XUANTIE_BINUTILS_REF="${XUANTIE_BINUTILS_REF:-9f8c7aebbeef4a8a0b5776a43f4d20fd1af7fb89}"
    XUANTIE_GDB_REF="${XUANTIE_GDB_REF:-${XUANTIE_BINUTILS_REF}}"
    XUANTIE_GLIBC_REF="${XUANTIE_GLIBC_REF:-97ef2ac29f1f4caf99d5f53baa9c0c0ce470bdc0}"
    XUANTIE_NEWLIB_REF="${XUANTIE_NEWLIB_REF:-00a83b57fca908d8fe712d1f9d979ab9d6813ec3}"
    XUANTIE_MUSL_REF="${XUANTIE_MUSL_REF:-85e0e3519655220688e757b9d5bfd314923548bd}"
    ;;
  *)
    echo "error: XUANTIE_LINE must be v3 or v2 (got '${XUANTIE_LINE}')" >&2
    exit 1
    ;;
esac

XUANTIE_GCC_URL="${XUANTIE_GCC_URL:-https://github.com/XUANTIE-RV/gcc.git}"
XUANTIE_BINUTILS_URL="${XUANTIE_BINUTILS_URL:-https://github.com/XUANTIE-RV/binutils-gdb.git}"
XUANTIE_GLIBC_URL="${XUANTIE_GLIBC_URL:-https://github.com/XUANTIE-RV/glibc.git}"
XUANTIE_NEWLIB_URL="${XUANTIE_NEWLIB_URL:-https://github.com/XUANTIE-RV/newlib.git}"
# GitHub mirror of git.musl-libc.org; the commit is the v1.2.2 tag, which is
# what the XuanTie v3 build system pins.
XUANTIE_MUSL_URL="${XUANTIE_MUSL_URL:-https://github.com/kraj/musl.git}"

PREFIX="$(abspath "${XUANTIE_PREFIX:-${XUANTIE_OUTPUT_DIR}/${TOOLCHAIN_NAME}}")"
SYSROOT="${PREFIX}/sysroot"
BUILD_DIR="${XUANTIE_BUILD_ROOT}/${TOOLCHAIN_NAME}"

GCC_SRC="${XUANTIE_SRC_DIR}/${GCC_SUBDIR}"
BINUTILS_SRC="${XUANTIE_SRC_DIR}/${BINUTILS_SUBDIR}"
GDB_SRC="${XUANTIE_SRC_DIR}/${GDB_SUBDIR}"
GLIBC_SRC="${XUANTIE_SRC_DIR}/${GLIBC_SUBDIR}"
NEWLIB_SRC="${XUANTIE_SRC_DIR}/${NEWLIB_SUBDIR}"
MUSL_SRC="${XUANTIE_SRC_DIR}/${MUSL_SUBDIR}"

TARGET="riscv${XLEN}-unknown-${TARGET_KIND}"
XUANTIE_PKG_VERSION="${XUANTIE_PKG_VERSION:-Xuantie-900 ${TARGET_KIND} toolchain V${XUANTIE_VERSION} (custom build)}"

# The config.guess copies in the older vendor submodules report arm64 macOS
# as arm-apple-darwin.  The vendor Makefile forwards CONFIGURE_HOST to each
# component configure, so pass the canonical build and host triplets there.
XUANTIE_HOST_CONFIGURE_FLAGS=""
case "$(uname -s):$(uname -m)" in
  Darwin:arm64)
    xuantie_host_triplet="aarch64-apple-darwin$(uname -r | cut -d. -f1)"
    XUANTIE_HOST_CONFIGURE_FLAGS="--build=${xuantie_host_triplet} --host=${xuantie_host_triplet}"
    ;;
esac

# The bundled zlib in the vendor binutils has an fdopen() macro that newer
# macOS SDKs also declare in stdio.h, so build against the system zlib.  The
# vendor Makefile only passes @with_system_zlib@ to GCC/GDB/newlib, so add
# the option to the flags forwarded to every component configure.
XUANTIE_CONFIGURE_HOST="--with-system-zlib"
if [ -n "${XUANTIE_HOST_CONFIGURE_FLAGS}" ]; then
  XUANTIE_CONFIGURE_HOST="${XUANTIE_HOST_CONFIGURE_FLAGS} --with-system-zlib"
fi

# Xcode ships a gm4 that autoconf cannot use (it rejects --gnu); point
# autoconf at Homebrew's GNU m4 when it is available.
if [ "$(uname -s)" = Darwin ] && [ -z "${M4:-}" ] && command -v brew >/dev/null 2>&1; then
  xuantie_brew_m4="$(brew --prefix m4 2>/dev/null || true)"
  if [ -n "${xuantie_brew_m4}" ] && [ -x "${xuantie_brew_m4}/bin/m4" ]; then
    export M4="${xuantie_brew_m4}/bin/m4"
  fi
fi

log()  { printf '\n==> [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

require_tools() {
  local tool
  for tool in git make tar curl flock gawk sed bison flex python3 patch; do
    command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
  done
}

# Fetch <ref> in a repository at <path>.  The repository is created when
# needed; refs can be branches, tags or commit IDs, which keeps the pins above
# usable with either.  A lock serialises the first fetch when several builds
# share one source checkout.
fetch_repo() {
  local path="$1" url="$2" ref="$3" label="$4"
  local lock="${XUANTIE_SRC_DIR}/.xuantie-${label}.lock"
  local marker="${path}/.xuantie-ref"

  mkdir -p -- "$(dirname -- "${lock}")"

  (
    flock 9

    if [ ! -d "${path}/.git" ]; then
      rm -rf -- "${path}"
      log "Cloning ${label} (${ref})"
      mkdir -p -- "$(dirname -- "${path}")"
      git init -q "${path}"
      git -C "${path}" remote add origin "${url}"
    else
      log "Reusing ${label} at ${path}"
    fi

    local head=""
    local pinned=0
    case "${ref}" in
      *[!0-9a-f]*) pinned=0 ;;
      *) [ "${#ref}" -eq 40 ] && pinned=1 || pinned=0 ;;
    esac
    if [ "${pinned}" = 1 ] && [ -f "${marker}" ] && \
       [ "$(cat -- "${marker}")" = "${ref}" ] && \
       git -C "${path}" cat-file -e "$(cat -- "${marker}")^{commit}" 2>/dev/null; then
      head="$(cat -- "${marker}")"
    fi

    if [ -z "${head}" ]; then
      log "Fetching ${label} ${ref}"
      git -C "${path}" fetch --depth 1 origin "${ref}"
      head="$(git -C "${path}" rev-parse 'FETCH_HEAD^{commit}')"
      printf '%s\n' "${head}" > "${marker}"
    fi

    git -C "${path}" checkout -q --detach "${head}"
    git -C "${path}" remote set-url origin "${url}"
  ) 9>"${lock}"
}

fetch_system() {
  # A gdb checkout (worktree or symlink) would make git refuse to check out
  # the superproject, because gdb is a gitlink there.
  rm -rf -- "${GDB_SRC}"
  fetch_repo "${XUANTIE_SRC_DIR}" "${XUANTIE_REPO_URL}" "${XUANTIE_SYSTEM_REF}" system
  log "Build system: $(git -C "${XUANTIE_SRC_DIR}" rev-parse --short HEAD) (${XUANTIE_SYSTEM_REF})"
}

fetch_components() {
  fetch_repo "${GCC_SRC}" "${XUANTIE_GCC_URL}" "${XUANTIE_GCC_REF}" gcc
  fetch_repo "${BINUTILS_SRC}" "${XUANTIE_BINUTILS_URL}" "${XUANTIE_BINUTILS_REF}" binutils

  # binutils and gdb are the same repository.  A linked worktree shares the
  # object store instead of cloning several hundred MB a second time.
  rm -rf -- "${GDB_SRC}"
  git -C "${BINUTILS_SRC}" worktree prune
  git -C "${BINUTILS_SRC}" worktree add -q --detach --force "${GDB_SRC}" HEAD

  case "${MAKE_TARGET}" in
    linux)  fetch_repo "${GLIBC_SRC}" "${XUANTIE_GLIBC_URL}" "${XUANTIE_GLIBC_REF}" glibc ;;
    musl)   fetch_repo "${MUSL_SRC}" "${XUANTIE_MUSL_URL}" "${XUANTIE_MUSL_REF}" musl ;;
    newlib) fetch_repo "${NEWLIB_SRC}" "${XUANTIE_NEWLIB_URL}" "${XUANTIE_NEWLIB_REF}" newlib ;;
    *) die "MAKE_TARGET must be linux, musl or newlib (got '${MAKE_TARGET}')" ;;
  esac
}

component_commit() {
  local path="$1"
  [ -d "${path}/.git" ] && git -C "${path}" rev-parse HEAD || echo unknown
}

XUANTIE_GCC_DEP_LIBS=()

host_deps_ready() {
  local p="${XUANTIE_HOST_DEPS_PREFIX}"
  [ -f "${p}/include/gmp.h" ] && [ -f "${p}/include/mpfr.h" ] && \
    [ -f "${p}/include/mpc.h" ] && [ -f "${p}/lib/libgmp.a" ] && \
    [ -f "${p}/lib/libmpfr.a" ] && [ -f "${p}/lib/libmpc.a" ]
}

fetch_host_dep_tarball() {
  local name="$1" url="$2" dir="$3"
  local src="${XUANTIE_HOST_DEPS_PREFIX}/src"
  mkdir -p -- "${src}"
  if [ ! -f "${src}/${name}" ]; then
    log "Downloading ${name}"
    curl -fsSL --retry 3 --retry-delay 2 -o "${src}/${name}.tmp" "${url}"
    mv -f -- "${src}/${name}.tmp" "${src}/${name}"
  fi
  if [ ! -d "${src}/${dir}" ]; then
    tar xf "${src}/${name}" -C "${src}"
  fi
}

build_host_dep() {
  local logfile="$1" dir="$2" configure_line="$3"
  log "Building host dependency ${dir}"
  if ! (
    cd "${XUANTIE_HOST_DEPS_PREFIX}/src/${dir}"
    eval "${configure_line}"
    make -j"${XUANTIE_MAKE_JOBS}"
    make install
  ) > "${logfile}" 2>&1; then
    tail -n 40 "${logfile}" >&2
    die "failed to build ${dir}; see ${logfile}"
  fi
}

prepare_host_deps() {
  local p="${XUANTIE_HOST_DEPS_PREFIX}"
  local infra="https://gcc.gnu.org/pub/gcc/infrastructure"

  # A locally built texinfo keeps binutils/GDB from trying to build their
  # manuals with a missing makeinfo (Ubuntu 26.04 does not ship texinfo).
  if [ -x "${p}/bin/makeinfo" ]; then
    export PATH="${p}/bin:${PATH}"
  fi

  case "${XUANTIE_DOWNLOAD_PREREQ}" in
    auto)
      if printf '#include <gmp.h>\n#include <mpfr.h>\n#include <mpc.h>\n' | \
           "${CC:-cc}" -E -x c - >/dev/null 2>&1; then
        log "Using system GMP/MPFR/MPC"
        return
      fi
      ;;
    1) ;;
    0)
      warn "GMP/MPFR/MPC headers not found and XUANTIE_DOWNLOAD_PREREQ=0"
      return
      ;;
    *) die "XUANTIE_DOWNLOAD_PREREQ must be auto, 0 or 1 (got '${XUANTIE_DOWNLOAD_PREREQ}')" ;;
  esac

  mkdir -p -- "${REPO_ROOT}/.sources"
  (
    flock 9

    if ! host_deps_ready; then
      mkdir -p -- "${p}/lib" "${p}/include"
      # GCC 15 defaults to C23, which breaks the long-long sanity tests in
      # older GMP/MPFR tarballs.  Build the host libraries as GNU C17.
      local dep_cflags="-O2 -std=gnu17"

      # These releases carry config.guess copies that understand
      # aarch64-apple-darwin, unlike the versions GCC used to bundle.
      fetch_host_dep_tarball gmp-6.3.0.tar.bz2 "${infra}/gmp-6.3.0.tar.bz2" gmp-6.3.0
      fetch_host_dep_tarball mpfr-4.2.2.tar.bz2 "${infra}/mpfr-4.2.2.tar.bz2" mpfr-4.2.2
      fetch_host_dep_tarball mpc-1.3.1.tar.gz "${infra}/mpc-1.3.1.tar.gz" mpc-1.3.1

      if [ ! -f "${p}/lib/libgmp.a" ]; then
        build_host_dep "${p}/build-gmp.log" gmp-6.3.0 \
          "CFLAGS='${dep_cflags}' ./configure ${XUANTIE_HOST_CONFIGURE_FLAGS} --prefix='${p}' --disable-shared --enable-static"
      fi
      if [ ! -f "${p}/lib/libmpfr.a" ]; then
        build_host_dep "${p}/build-mpfr.log" mpfr-4.2.2 \
          "CFLAGS='${dep_cflags}' ./configure ${XUANTIE_HOST_CONFIGURE_FLAGS} --prefix='${p}' --with-gmp='${p}' --disable-shared --enable-static"
      fi
      if [ ! -f "${p}/lib/libmpc.a" ]; then
        build_host_dep "${p}/build-mpc.log" mpc-1.3.1 \
          "CFLAGS='${dep_cflags}' ./configure ${XUANTIE_HOST_CONFIGURE_FLAGS} --prefix='${p}' --with-gmp='${p}' --with-mpfr='${p}' --disable-shared --enable-static"
      fi

      # The XuanTie build system forwards --with-libexpat-prefix for this
      # same prefix.  Make the system expat visible there as well.
      if [ ! -f "${p}/include/expat.h" ]; then
        local expat_a
        expat_a="$(${CC:-cc} -print-file-name=libexpat.a 2>/dev/null || true)"
        if [ -n "${expat_a}" ] && [ -f "${expat_a}" ]; then
          cp -a -- "${expat_a}" "${p}/lib/"
        else
          warn "libexpat.a not found; GDB may fail to find expat"
        fi
        local header
        for header in /usr/include/expat.h /usr/include/expat_external.h; do
          if [ -f "${header}" ]; then
            cp -a -- "${header}" "${p}/include/"
          fi
        done
      fi
    fi
  ) 9>"${REPO_ROOT}/.sources/.xuantie-host-deps.lock"

  host_deps_ready || die "host GMP/MPFR/MPC build did not complete in ${p}"
  XUANTIE_GCC_DEP_LIBS=(--with-gcc-dep-libs="${p}")

  # The in-tree copies (if a previous run executed download_prerequisites)
  # would make GCC try to build its own ISL, which does not inherit the
  # --with-gmp prefix.  The host prefix is the single source of truth.
  local dep
  for dep in gmp mpfr mpc isl; do
    if [ -d "${GCC_SRC}/${dep}" ]; then
      log "Removing in-tree GCC prerequisite ${dep}"
      rm -rf -- "${GCC_SRC}/${dep}"
    fi
  done

  if [ -x "${p}/bin/makeinfo" ]; then
    export PATH="${p}/bin:${PATH}"
  fi
  log "Using host GMP/MPFR/MPC from ${p}"
}

prepare_dirs() {
  if [ "${XUANTIE_CLEAN}" = 1 ]; then
    log "Removing previous build and install trees"
    rm -rf -- "${BUILD_DIR}" "${PREFIX}"
  fi
  mkdir -p -- "${BUILD_DIR}" "${XUANTIE_OUTPUT_DIR}" "$(dirname -- "${PREFIX}")"
}

configure_build() {
  local -a args=(
    --prefix="${PREFIX}"
    --with-arch="${ARCH}"
    --with-abi="${ABI}"
    --with-tune="${TUNE}"
    --with-pkgversion="${XUANTIE_PKG_VERSION}"
  )

  if [ "${XUANTIE_LINE}" = v3 ]; then
    args+=(--with-isa-spec=20191213)
  fi
  if [ "${#XUANTIE_GCC_DEP_LIBS[@]}" -gt 0 ]; then
    args+=("${XUANTIE_GCC_DEP_LIBS[@]}")
  fi
  if [ "${MULTILIB}" = 1 ]; then
    args+=(--enable-multilib)
  else
    args+=(--disable-multilib)
  fi

  log "Configuring ${TOOLCHAIN_NAME}"
  ( cd "${BUILD_DIR}" && "${XUANTIE_SRC_DIR}/configure" "${args[@]}" )
}

build_toolchain() {
  # GCC 14 talks to the vendor backend through __THEAD_VERSION__, which the
  # official XuanTie builds define with -DTHEAD_VERSION_NUMBER=<version>.
  # Host GCC 15 defaults to C23, which turns long-standing binutils/readline
  # constructs into hard errors; keep the host tools on GNU C17.  Clang 16+
  # makes implicit function declarations an error in C99 and later, which
  # trips the older vendor sources on macOS, so keep that a warning.
  export CFLAGS="${CFLAGS:--g -O2} -std=gnu17 -Wno-error=implicit-function-declaration -DTHEAD_VERSION_NUMBER=${XUANTIE_VERSION}"
  export CXXFLAGS="${CXXFLAGS:--g -O2} -DTHEAD_VERSION_NUMBER=${XUANTIE_VERSION}"
  export GCC_CXXFLAGS_EXTRA="${GCC_CXXFLAGS_EXTRA:-} -DTHEAD_VERSION_NUMBER=${XUANTIE_VERSION}"

  if ! command -v makeinfo >/dev/null 2>&1; then
    warn "makeinfo not found; documentation build may fail"
  fi

  log "Building ${MAKE_TARGET} (jobs=${XUANTIE_MAKE_JOBS})"
  local -a make_args=()
  if [ "${#XUANTIE_GCC_DEP_LIBS[@]}" -gt 0 ]; then
    # GDB's configure uses ---with-libgmp-prefix/libmpfr-prefix (gnulib),
    # while GCC uses --with-gmp/--with-mpfr/--with-mpc.  The XuanTie
    # Makefile only forwards the latter set; add the gnulib spellings.
    local dep="${XUANTIE_GCC_DEP_LIBS[0]#--with-gcc-dep-libs=}"
    make_args+=("CONFIGURE_GCC_DEP_LIBS=--with-gmp=${dep} --with-mpfr=${dep} --with-mpc=${dep} --with-libexpat-prefix=${dep} --with-libmpfr-prefix=${dep} --with-libgmp-prefix=${dep}")
  fi
  if [ -n "${XUANTIE_CONFIGURE_HOST}" ]; then
    make_args+=("CONFIGURE_HOST=${XUANTIE_CONFIGURE_HOST}")
  fi
  ( cd "${BUILD_DIR}" && \
      make -j"${XUANTIE_MAKE_JOBS}" ${make_args[@]+"${make_args[@]}"} "${MAKE_TARGET}" )
}

write_toolchain_info() {
  local libc
  case "${MAKE_TARGET}" in
    linux)  libc="glibc" ;;
    musl)   libc="musl" ;;
    newlib) libc="newlib" ;;
  esac

  {
    echo "toolchain: ${TOOLCHAIN_NAME}"
    echo "source: ${XUANTIE_REPO_URL}"
    echo "system_ref: ${XUANTIE_SYSTEM_REF}"
    echo "version: ${XUANTIE_VERSION}"
    echo "target: ${TARGET}"
    echo "arch: ${ARCH}"
    echo "abi: ${ABI}"
    echo "tune: ${TUNE}"
    echo "multilib: ${MULTILIB}"
    echo "libc: ${libc}"
    echo "pkgversion: ${XUANTIE_PKG_VERSION}"
    echo "gcc_commit: $(component_commit "${GCC_SRC}")"
    echo "binutils_commit: $(component_commit "${BINUTILS_SRC}")"
    echo "gdb_commit: $(component_commit "${BINUTILS_SRC}")"
    case "${MAKE_TARGET}" in
      linux)  echo "glibc_commit: $(component_commit "${GLIBC_SRC}")" ;;
      musl)   echo "musl_commit: $(component_commit "${MUSL_SRC}")" ;;
      newlib) echo "newlib_commit: $(component_commit "${NEWLIB_SRC}")" ;;
    esac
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
  "${gxx}" --version | head -n 1
  "${gdb}" --version | head -n 1
  log "target: $("${gcc}" -dumpmachine)"
  log "sysroot: $("${gcc}" -print-sysroot)"

  local thead_version
  thead_version="$("${gcc}" -E -dM - </dev/null | sed -n 's/^#define __THEAD_VERSION__ "\(.*\)"$/\1/p')"
  if [ -n "${thead_version}" ] && [ "${thead_version}" != "${XUANTIE_VERSION}" ]; then
    warn "__THEAD_VERSION__ is '${thead_version}', expected '${XUANTIE_VERSION}'"
  fi
  log "__THEAD_VERSION__: ${thead_version:-undefined}"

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
  log "  target=${TARGET}  arch=${ARCH}  abi=${ABI}  tune=${TUNE}  multilib=${MULTILIB}"
  log "  source=${XUANTIE_REPO_URL} (${XUANTIE_SYSTEM_REF})"
  log "  prefix=${PREFIX}"
  log "  jobs=${XUANTIE_MAKE_JOBS}"

  require_tools
  prepare_dirs
  if [ "${XUANTIE_SKIP_FETCH:-0}" = 1 ]; then
    log "Skipping source fetch (XUANTIE_SKIP_FETCH=1)"
    [ -d "${GCC_SRC}/.git" ] || die "GCC source missing: ${GCC_SRC}"
    [ -d "${BINUTILS_SRC}/.git" ] || die "binutils source missing: ${BINUTILS_SRC}"
    [ -e "${GDB_SRC}/.git" ] || die "GDB source missing: ${GDB_SRC}"
    case "${MAKE_TARGET}" in
      linux)  [ -d "${GLIBC_SRC}/.git" ] || die "glibc source missing: ${GLIBC_SRC}" ;;
      musl)   [ -d "${MUSL_SRC}/.git" ] || die "musl source missing: ${MUSL_SRC}" ;;
      newlib) [ -d "${NEWLIB_SRC}/.git" ] || die "newlib source missing: ${NEWLIB_SRC}" ;;
    esac
  else
    fetch_system
    fetch_components
  fi
  prepare_host_deps
  configure_build
  build_toolchain
  write_toolchain_info
  verify_toolchain

  if [ "${XUANTIE_KEEP_BUILD}" != 1 ]; then
    log "Removing build tree ${BUILD_DIR}"
    rm -rf -- "${BUILD_DIR}"
  fi

  log "Done: ${TOOLCHAIN_NAME} in $((SECONDS - started))s"
  log "Toolchain: ${PREFIX}"
  if [ "${XUANTIE_KEEP_BUILD}" = 1 ]; then
    log "Build tree: ${BUILD_DIR}"
  fi
}

main "$@"
