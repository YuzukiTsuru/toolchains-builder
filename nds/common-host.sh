#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Host-side helpers shared by the nds build scripts (common.sh,
# common-musl.sh and common-elf.sh).
#
# The scripts started out on Ubuntu.  Building the same toolchains on macOS
# needs a few adjustments:
#
#   * realpath(1) is BSD there and has no -m option;
#   * nproc(1) does not exist;
#   * sha256sum(1) is normally shasum(1);
#   * config.guess from GCC 10.4 reports arm64 macOS as arm-apple-darwin,
#     so configure must be told the canonical aarch64-apple-darwin triplet;
#   * Homebrew's GMP/MPFR/MPC are not in the compiler's default search path,
#     and linking them dynamically would leave the packaged toolchain
#     dependent on Homebrew.  Static host copies are built instead, exactly
#     like the xuantie scripts do.
#
# This file only defines functions and variables; sourcing it has no side
# effects beyond the array setup below.  When nds_prepare_host_deps is
# called it expects REPO_ROOT, GCC_SRC, NDS_DOWNLOAD_PREREQ and
# NDS_MAKE_JOBS to be set, and log/warn/die to be defined.
# ---------------------------------------------------------------------------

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

# Portable CPU count.
nds_default_jobs() {
  if command -v nproc >/dev/null 2>&1; then
    nproc
  elif command -v sysctl >/dev/null 2>&1; then
    sysctl -n hw.ncpu
  else
    getconf _NPROCESSORS_ONLN 2>/dev/null || printf '1\n'
  fi
}

# sha256sum(1) on Linux, shasum(1) on macOS.  Accepts the same arguments
# (notably "-c -").
nds_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$@"
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$@"
  else
    printf 'error: sha256sum or shasum is required\n' >&2
    return 1
  fi
}

# Canonical host triplet for the configure invocations.  Only arm64 macOS
# needs an override; every other supported host is detected correctly by
# the config.guess copies in the source trees.
NDS_HOST_TRIPLET=""
NDS_BUILD_ARGS=()
NDS_HOST_ARGS=()
case "$(uname -s):$(uname -m)" in
  Darwin:arm64)
    NDS_HOST_TRIPLET="aarch64-apple-darwin$(uname -r | cut -d. -f1)"
    NDS_BUILD_ARGS=(--build="${NDS_HOST_TRIPLET}")
    NDS_HOST_ARGS=(--build="${NDS_HOST_TRIPLET}" --host="${NDS_HOST_TRIPLET}")
    ;;
esac

# Static host GMP/MPFR/MPC.  They are built only when the system does not
# provide development headers (NDS_DOWNLOAD_PREREQ=auto) or when the user
# asks for them explicitly (NDS_DOWNLOAD_PREREQ=1).
NDS_HOST_DEPS_PREFIX="${NDS_HOST_DEPS_PREFIX:-${REPO_ROOT}/.sources/host-deps}"
NDS_HOST_DEPS_GCC_ARGS=()
NDS_HOST_DEPS_GDB_ARGS=()

nds_host_deps_ready() {
  local p="${NDS_HOST_DEPS_PREFIX}"
  [ -f "${p}/include/gmp.h" ] && [ -f "${p}/include/mpfr.h" ] && \
    [ -f "${p}/include/mpc.h" ] && [ -f "${p}/lib/libgmp.a" ] && \
    [ -f "${p}/lib/libmpfr.a" ] && [ -f "${p}/lib/libmpc.a" ]
}

nds_fetch_host_dep() {
  local name="$1" url="$2" dir="$3"
  local src="${NDS_HOST_DEPS_PREFIX}/src"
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

nds_build_host_dep() {
  local logfile="$1" dir="$2" configure_line="$3"
  log "Building host dependency ${dir}"
  if ! (
    cd "${NDS_HOST_DEPS_PREFIX}/src/${dir}"
    eval "${configure_line}"
    make -j"${NDS_MAKE_JOBS}"
    make install
  ) > "${logfile}" 2>&1; then
    tail -n 40 "${logfile}" >&2
    die "failed to build ${dir}; see ${logfile}"
  fi
}

nds_prepare_host_deps() {
  local p="${NDS_HOST_DEPS_PREFIX}"
  local infra="https://gcc.gnu.org/pub/gcc/infrastructure"

  case "${NDS_DOWNLOAD_PREREQ}" in
    auto)
      if printf '#include <gmp.h>\n#include <mpfr.h>\n#include <mpc.h>\n' | \
           "${CC:-cc}" -E -x c - >/dev/null 2>&1; then
        log "Using system GMP/MPFR/MPC"
        return
      fi
      ;;
    1) ;;
    0)
      warn "GMP/MPFR/MPC headers not found and NDS_DOWNLOAD_PREREQ=0"
      return
      ;;
    *) die "NDS_DOWNLOAD_PREREQ must be auto, 0 or 1 (got '${NDS_DOWNLOAD_PREREQ}')" ;;
  esac

  if ! nds_host_deps_ready; then
    mkdir -p -- "${p}/lib" "${p}/include"
    # GCC 15 defaults to C23, which breaks the long-long sanity tests in
    # older GMP/MPFR releases.  Build the host libraries as GNU C17.
    local dep_cflags="-O2 -std=gnu17"
    local host_args=""
    if [ -n "${NDS_HOST_TRIPLET}" ]; then
      host_args="--build=${NDS_HOST_TRIPLET} --host=${NDS_HOST_TRIPLET}"
    fi

    nds_fetch_host_dep gmp-6.3.0.tar.bz2 "${infra}/gmp-6.3.0.tar.bz2" gmp-6.3.0
    nds_fetch_host_dep mpfr-4.2.2.tar.bz2 "${infra}/mpfr-4.2.2.tar.bz2" mpfr-4.2.2
    nds_fetch_host_dep mpc-1.3.1.tar.gz "${infra}/mpc-1.3.1.tar.gz" mpc-1.3.1

    if [ ! -f "${p}/lib/libgmp.a" ]; then
      nds_build_host_dep "${p}/build-gmp.log" gmp-6.3.0 \
        "CFLAGS='${dep_cflags}' ./configure ${host_args} --prefix='${p}' --disable-shared --enable-static"
    fi
    if [ ! -f "${p}/lib/libmpfr.a" ]; then
      nds_build_host_dep "${p}/build-mpfr.log" mpfr-4.2.2 \
        "CFLAGS='${dep_cflags}' ./configure ${host_args} --prefix='${p}' --with-gmp='${p}' --disable-shared --enable-static"
    fi
    if [ ! -f "${p}/lib/libmpc.a" ]; then
      nds_build_host_dep "${p}/build-mpc.log" mpc-1.3.1 \
        "CFLAGS='${dep_cflags}' ./configure ${host_args} --prefix='${p}' --with-gmp='${p}' --with-mpfr='${p}' --disable-shared --enable-static"
    fi
  fi

  nds_host_deps_ready || die "host GMP/MPFR/MPC build did not complete in ${p}"

  NDS_HOST_DEPS_GCC_ARGS=(
    --with-gmp="${p}" --with-mpfr="${p}" --with-mpc="${p}"
  )
  NDS_HOST_DEPS_GDB_ARGS=(
    --with-gmp="${p}" --with-mpfr="${p}" --with-mpc="${p}"
    --with-libgmp-prefix="${p}" --with-libmpfr-prefix="${p}"
  )

  # In-tree copies (left by a previous download_prerequisites run) would
  # take precedence over --with-gmp and link against a different build.
  local dep
  for dep in gmp mpfr mpc isl; do
    if [ -d "${GCC_SRC}/${dep}" ]; then
      log "Removing in-tree GCC prerequisite ${dep}"
      rm -rf -- "${GCC_SRC}/${dep}"
    fi
  done
  log "Using static host GMP/MPFR/MPC from ${p}"
}
