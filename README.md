# toolchains-builder

Build scripts and CI for prebuilt RISC-V GNU toolchains.

Each vendor/toolchain family lives in its own directory and produces a
self-contained, relocatable toolchain tree plus a CI artifact:

```
nds/        Andes (AndeStar V5) GNU toolchains
xuantie/    XuanTie (XUANTIE-RV) GNU toolchains
build/      build trees (generated)
output/     installed toolchains (generated)
.sources/   upstream source checkouts (generated)
```

## Andes GNU toolchain 5.2.2 (glibc / musl)

The scripts build the `ast-v5_2_2-release-v5` branch of
[andestech/nds-gnu-toolchain](https://github.com/andestech/nds-gnu-toolchain):

| Script | Target | `-march` | ABI | XLEN |
| --- | --- | --- | --- | --- |
| `nds/build-nds32le-linux-glibc-v5.sh` | riscv32-linux | rv32imacxandes | ilp32 | 32 |
| `nds/build-nds32le-linux-glibc-v5d.sh` | riscv32-linux | rv32imafdcxandes | ilp32d | 32 |
| `nds/build-nds32le-linux-musl-v5d.sh` | riscv32-linux-musl | rv32imafdcxandes | ilp32d | 32 |
| `nds/build-nds64le-linux-glibc-v5.sh` | riscv64-linux | rv64imacxandes | lp64 | 64 |
| `nds/build-nds64le-linux-glibc-v5d.sh` | riscv64-linux | rv64imafdcxandes | lp64d | 64 |
| `nds/build-nds32le-elf-v5.sh` | riscv32-elf | rv32imcxandes | ilp32 | 32 |

Component versions in this release: GCC 10.4, binutils 2.38, glibc 2.35,
GDB 12, Linux 5.4 UAPI headers. The musl toolchain uses musl 1.2.4 plus the
Andes patch in `nds/patches/musl-1.2.4-andes.patch`, which adds riscv32
support and carries the vendor bug fixes.

The ELF script follows the vendor's `build_elf_toolchain.sh`: newlib instead
of a C library sysroot, `--with-multilib-list=dsp`, the Andes bare-metal GCC
options and a GDB with the simulator enabled. It installs to
`output/nds32le-elf-v5/`.

### Requirements

Linux x86_64, Linux arm64 and macOS arm64 (Apple Silicon) are supported
hosts; the CI matrix builds on Ubuntu 22.04, Ubuntu 22.04 arm64 and macOS 15.
Newer hosts may compile the toolchain sources with stricter defaults; if you
hit that, build inside an Ubuntu 22.04 container.

On Debian/Ubuntu:

```sh
sudo apt-get install -y --no-install-recommends \
  autoconf automake bc bison bzip2 curl flex gawk gperf git \
  libexpat1-dev libgmp-dev libmpc-dev libmpfr-dev libncurses-dev \
  libtool m4 patch patchutils python3 texinfo wget zlib1g-dev zstd
```

On macOS, install the Xcode command line tools and the Homebrew packages the
build needs. glibc requires GNU make 4, while Xcode ships 3.81:

```sh
brew install autoconf automake bc bison coreutils flex gawk gperf gnu-sed \
  libtool patchutils texinfo make flock zstd

export PATH="$(brew --prefix make)/libexec/gnubin:$PATH"
export PATH="$(brew --prefix coreutils)/libexec/gnubin:$PATH"
export PATH="$(brew --prefix gnu-sed)/libexec/gnubin:$(brew --prefix gawk)/libexec/gnubin:$PATH"
export PATH="$(brew --prefix bison)/bin:$(brew --prefix flex)/bin:$(brew --prefix bc)/bin:$(brew --prefix m4)/bin:$PATH"
export MAKE="$(brew --prefix make)/libexec/gnubin/make"
export GNUMAKE="${MAKE}"
export M4="$(brew --prefix m4)/bin/m4"
mkdir -p /tmp/toolchain-gnubin
ln -sf "${M4}" /tmp/toolchain-gnubin/gm4
export PATH="/tmp/toolchain-gnubin:$PATH"
ulimit -n 65536 || true
```

A glibc build must run on a case-sensitive filesystem: glibc creates both
`.os` and `.oS` objects, and the Linux UAPI headers contain names such as
`ipt_ecn.h`/`ipt_ECN.h`, which collide on the default APFS volume. The CI
jobs mount a case-sensitive sparse image and keep the source checkouts, build
trees and install trees on it. The same can be done locally:

```sh
hdiutil create -type SPARSE -fs "Case-sensitive APFS" -size 60g \
  -volname cs-build /tmp/cs-build.sparseimage
mkdir -p /tmp/cs-root
hdiutil attach /tmp/cs-build.sparseimage -mountpoint /tmp/cs-root

export NDS_SRC_DIR=/tmp/cs-root/sources/nds-gnu-toolchain
export NDS_BUILD_ROOT=/tmp/cs-root/build
export NDS_OUTPUT_DIR=/tmp/cs-root/output
export NDS_HOST_DEPS_PREFIX=/tmp/cs-root/host-deps
./nds/build-nds32le-linux-glibc-v5d.sh

hdiutil detach /tmp/cs-root
```

The xuantie scripts take the equivalent `XUANTIE_SRC_DIR`,
`XUANTIE_BUILD_ROOT`, `XUANTIE_OUTPUT_DIR` and `XUANTIE_HOST_DEPS_PREFIX`
variables.

If the system has no GMP/MPFR/MPC development headers (typical on macOS),
the scripts build static copies under `.sources/host-deps/`, so the installed
toolchain does not depend on Homebrew libraries at runtime.  The 2019
`config.guess` in GCC 10.4 misdetects arm64 macOS, so the scripts pass the
canonical `aarch64-apple-darwin` triplet to configure explicitly.

### Build

```sh
./nds/build-nds32le-linux-glibc-v5d.sh
```

The musl variant uses the same workflow:

```sh
./nds/build-nds32le-linux-musl-v5d.sh
```

The script clones the upstream repository and its submodules into
`.sources/nds-gnu-toolchain` on first run, builds binutils, a bootstrap GCC,
glibc, the final GCC and GDB, then installs to
`output/<toolchain-name>/` and links a test program to verify the sysroot.

The installed tree is relocatable: GCC records its sysroot relative to the
install prefix and passes the relocated path to the linker, so the whole
`output/<toolchain-name>/` directory can be moved or tarred and extracted
anywhere.

### Environment variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `NDS_BRANCH` | `ast-v5_2_2-release-v5` | upstream branch or tag |
| `NDS_REPO_URL` | `https://github.com/andestech/nds-gnu-toolchain.git` | source repository |
| `NDS_SRC_DIR` | `.sources/nds-gnu-toolchain` | source checkout |
| `NDS_BUILD_ROOT` | `build` | build trees |
| `NDS_OUTPUT_DIR` | `output` | install root |
| `NDS_PREFIX` | `output/<toolchain-name>` | override install prefix |
| `NDS_MAKE_JOBS` | CPU count | parallel make jobs (`nproc` or `sysctl`) |
| `NDS_KEEP_BUILD` | `1` | `0` deletes each stage's build tree after install |
| `NDS_CLEAN` | `0` | `1` deletes the build tree and prefix first |
| `NDS_DOWNLOAD_PREREQ` | `auto` | `auto`/`0`/`1`: use system GMP/MPFR/MPC or build static host copies |
| `NDS_HOST_DEPS_PREFIX` | `.sources/host-deps` | static host GMP/MPFR/MPC prefix |
| `NDS_MUSL_VERSION` | `1.2.4` | musl release used by the musl scripts |
| `NDS_MUSL_URL` | musl.libc.org release URL | musl source tarball |
| `NDS_MUSL_SHA256` | built-in 1.2.4 hash | expected tarball SHA256 (empty disables the check) |
| `NDS_MUSL_SRC_DIR` | `.sources/musl-<version>` | extracted musl source |
| `NDS_MUSL_PATCH` | `nds/patches/musl-<version>-andes.patch` | patch applied after extraction (empty disables) |

Example:

```sh
NDS_BRANCH=ast-v5_2_2-release-v5 \
NDS_MAKE_JOBS=8 \
NDS_KEEP_BUILD=0 \
./nds/build-nds32le-linux-glibc-v5d.sh
```

### CI

`.github/workflows/nds-toolchain.yml` builds
`nds32le-linux-glibc-v5d` by default on three hosts: `ubuntu-22.04`
(`linux-x86_64`), `ubuntu-22.04-arm` (`linux-arm64`) and `macos-15`
(`macos-arm64`). The other scripts stay available and can be selected
manually. It runs on pushes that touch `nds/`, on pull requests, and on
manual dispatch:

- `branch`: upstream branch or tag to build (default
  `ast-v5_2_2-release-v5`)
- `toolchains`: space-separated subset, e.g.
  `nds32le-linux-glibc-v5d` or `nds32le-linux-musl-v5d`
  (empty builds `nds32le-linux-glibc-v5d`)
- `release_tag`: release to publish (default `nds-latest`; empty = build
  artifacts only)

Every selected toolchain is built for all three hosts. Each job uploads a
`zstd` tarball named
`<toolchain>-<branch>-<host>.tar.zst`, its SHA-256 and a per-host metadata
JSON as workflow artifacts.

### Releases and manifest

Manual runs publish to the rolling `nds-latest` release by default; pushing
a tag named `nds-*` publishes to that tag instead. A run that builds several
toolchains publishes them together; separate runs publishing to the same tag
merge their entries by toolchain name and host, so glibc and musl can be
published incrementally.

Every release contains:

- `<toolchain>-<branch>-<host>.tar.zst` and `.sha256`
- `<toolchain>-<host>.json` metadata
- `manifest.json` listing every toolchain/host pair in the release

Stable manifest URL:

```
https://github.com/<owner>/<repo>/releases/download/nds-latest/manifest.json
```

Since `nds-latest` is marked as the latest release, this also works:

```
https://github.com/<owner>/<repo>/releases/latest/download/manifest.json
```

The manifest contains the release tag, upstream branch, generation time and
one entry per toolchain and host with target/arch/ABI/libc, source commit,
file name, SHA-256, byte size and direct download URL:

```json
{
  "schema": 2,
  "generated_at": "2026-11-25T12:00:00Z",
  "release": {
    "tag": "nds-latest",
    "url": "https://github.com/<owner>/<repo>/releases/tag/nds-latest",
    "manifest_url": "https://github.com/<owner>/<repo>/releases/download/nds-latest/manifest.json"
  },
  "upstream": {
    "repository": "https://github.com/andestech/nds-gnu-toolchain",
    "branch": "ast-v5_2_2-release-v5"
  },
  "toolchains": [
    {
      "name": "nds32le-linux-glibc-v5d",
      "host": "linux-x86_64",
      "target": "riscv32-linux",
      "arch": "rv32imafdcxandes",
      "abi": "ilp32d",
      "libc": "glibc 2.35",
      "branch": "ast-v5_2_2-release-v5",
      "commit": "f73a8e2d655081707cdf0d9acd37d048987307ee",
      "file": "nds32le-linux-glibc-v5d-ast-v5_2_2-release-v5-linux-x86_64.tar.zst",
      "sha256": "...",
      "size": 462000000,
      "url": "https://github.com/<owner>/<repo>/releases/download/nds-latest/nds32le-linux-glibc-v5d-ast-v5_2_2-release-v5-linux-x86_64.tar.zst"
    }
  ]
}
```

Locally the same commands can be reproduced outside Actions; the scripts do
not depend on any CI-specific tooling.

### Adding another toolchain

Create a new script that sets `TOOLCHAIN_NAME`, `TARGET`, `ARCH`, `ABI`,
`CPU`, `XLEN` and sources `common.sh` (or `common-elf.sh` for a bare-metal
newlib toolchain). A musl toolchain, for example, will mostly change the
library stage and the target triple. The CI workflows discover every
`nds/build-*.sh` and `xuantie/build-*.sh` automatically; add the new name to
the `default` list in the prepare job if it should build on every push.

## XuanTie GNU toolchain (v3.4.1 / v2.10.2)

The scripts under `xuantie/` build
[XUANTIE-RV/xuantie-gnu-toolchain](https://github.com/XUANTIE-RV/xuantie-gnu-toolchain).
This repository is a riscv-gnu-toolchain fork with its own `configure` and
`Makefile`, so the scripts check out the build system, check out the vendor
submodules at pinned refs, and then run `make linux`, `make musl` or
`make newlib` instead of re-implementing the stages.

The build-system repository was last updated for V3.0.1 (April 2025), while
the vendor submodule branches have moved on. The v3 scripts therefore use the
V3.0.1 build system with the V3.4.1 submodule snapshot:

| Component | Ref |
| --- | --- |
| build system | tag `V3.0.1` |
| GCC | `xuantie-gcc-14.3.0` @ `3f7b8ef` (V3.4.1, GCC 14.3.0) |
| binutils / GDB | `xuantie-binutils-gdb-2.42` @ `873ae82` (V3.4.1) |
| glibc | `riscv-glibc-2.33-thead` @ `29dd660` |
| newlib | `xuantie-newlib-3.2.0` @ `3b9125b` |
| musl | upstream v1.2.2 @ `85e0e35` |
| Linux UAPI headers | 6.6, from the build-system tree |

The V3.3.0 vendor commit is no longer reachable on GitHub (the branch heads
were replaced by V3.4.1), so V3.4.1 is the closest available source snapshot.
Every ref can be overridden with the `XUANTIE_*_REF` variables listed below.

The v2 scripts use the `V2.10.2` tag and its pinned submodules (GCC 10.4.0,
binutils/GDB 2.35, glibc 2.33, newlib). GitHub has no `V2.10.0` tag; V2.10.2
is the only public source snapshot of the 2.10 line.

| Script | Version | Target | `-march` / `-mabi` | libc |
| --- | --- | --- | --- | --- |
| `xuantie/build-xuantie64-linux-glibc-v3.4.1.sh` | V3.4.1 | riscv64-linux-gnu | rv64gc / lp64d | glibc |
| `xuantie/build-xuantie64-linux-musl-v3.4.1.sh` | V3.4.1 | riscv64-linux-musl | rv64gc / lp64d | musl |
| `xuantie/build-xuantie64-elf-v3.4.1.sh` | V3.4.1 | riscv64-elf | rv64gc / lp64d | newlib |
| `xuantie/build-xuantie64-linux-glibc-v2.10.2.sh` | V2.10.2 | riscv64-linux-gnu | rv64gc / lp64d | glibc |
| `xuantie/build-xuantie64-linux-musl-v2.10.2.sh` | V2.10.2 | riscv64-linux-musl | rv64gc / lp64d | musl |
| `xuantie/build-xuantie64-elf-v2.10.2.sh` | V2.10.2 | riscv64-elf | rv64gc / lp64d | newlib |

All configurations build the vendor multilib set with `--with-tune=rocket`
and `--enable-multilib`, matching the official Xuantie-900 packages. The v3
build system additionally gets `--with-isa-spec=20191213`. GCC is built with
`-DTHEAD_VERSION_NUMBER=<version>` so that `__THEAD_VERSION__` reports the
vendor version.

### Build

```sh
./xuantie/build-xuantie64-linux-glibc-v3.4.1.sh
```

The script clones the build system and submodules into
`.sources/xuantie-gnu-toolchain-v3/` (or `...-v2/`), runs the build in
`build/<toolchain-name>/`, installs to `output/<toolchain-name>/` and then
compiles C and C++ test programs. The installed tree is relocatable like the
nds trees.

The host requirements are the same as for the nds toolchains (see
"Requirements" above): the Debian/Ubuntu packages, or on macOS the Homebrew
packages plus GNU make 4 and `flock`.  A glibc build must run on a
case-sensitive filesystem; the CI jobs mount a case-sensitive sparse image
and keep the source checkouts, build trees and install trees on it (see the
`NDS_*` variables in the example above).  The vendor build system invokes
`flock` directly, so `brew install flock` is required on macOS.

If the host has no GMP/MPFR/MPC development headers (or no `makeinfo`), the
script builds static host copies into `.sources/host-deps/` and points GCC and
GDB at them.  The Linux CI jobs install the distribution packages instead;
the macOS jobs let the script build the static copies, so the packaged
toolchain does not depend on Homebrew libraries.
On arm64 macOS the scripts pass the canonical `aarch64-apple-darwin` build
and host triplets to the component configures, because the `config.guess`
copies in the older vendor submodules report `arm-apple-darwin`.

### Environment variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `XUANTIE_SYSTEM_REF` | `V3.0.1` / `V2.10.2` | build-system branch, tag or commit |
| `XUANTIE_REPO_URL` | `https://github.com/XUANTIE-RV/xuantie-gnu-toolchain.git` | build-system repository |
| `XUANTIE_SRC_DIR` | `.sources/xuantie-gnu-toolchain-<line>` | source checkout |
| `XUANTIE_BUILD_ROOT` | `build` | build trees |
| `XUANTIE_OUTPUT_DIR` | `output` | install root |
| `XUANTIE_PREFIX` | `output/<toolchain-name>` | override install prefix |
| `XUANTIE_MAKE_JOBS` | CPU count | parallel make jobs (`nproc` or `sysctl`) |
| `XUANTIE_KEEP_BUILD` | `1` | `0` deletes the build tree after install |
| `XUANTIE_CLEAN` | `0` | `1` deletes the build tree and prefix first |
| `XUANTIE_DOWNLOAD_PREREQ` | `auto` | `auto`/`0`/`1`: use system GMP/MPFR/MPC or build them |
| `XUANTIE_HOST_DEPS_PREFIX` | `.sources/host-deps` | host GMP/MPFR/MPC/texinfo prefix |
| `XUANTIE_SKIP_FETCH` | `0` | `1` reuses a prepared source tree (parallel builds) |
| `XUANTIE_GCC_REF` | V3.4.1 / V2.10.2 commit | GCC submodule ref |
| `XUANTIE_BINUTILS_REF` | V3.4.1 / V2.10.2 commit | binutils submodule ref |
| `XUANTIE_GDB_REF` | same as binutils | GDB submodule ref |
| `XUANTIE_GLIBC_REF` | vendor pin | glibc submodule ref |
| `XUANTIE_NEWLIB_REF` | vendor pin | newlib submodule ref |
| `XUANTIE_MUSL_REF` | musl v1.2.2 | musl submodule ref |
| `XUANTIE_MUSL_URL` | GitHub musl mirror | musl repository |
| `XUANTIE_PKG_VERSION` | generated | `--with-pkgversion` banner string |

Example selecting a different snapshot:

```sh
XUANTIE_GCC_REF=xuantie-gcc-14.3.0 \
XUANTIE_BINUTILS_REF=xuantie-binutils-gdb-2.42 \
./xuantie/build-xuantie64-elf-v3.4.1.sh
```

### CI

`.github/workflows/xuantie-toolchain.yml` mirrors the nds workflow. It builds
the glibc and musl variants of V3.4.1 and V2.10.2 by default on
`linux-x86_64` (`ubuntu-22.04`), `linux-arm64` (`ubuntu-22.04-arm`) and
`macos-arm64` (`macos-15`) on pushes that touch `xuantie/`, and accepts a
space-separated `toolchains` list on manual dispatch (for example all six
names). Every selected toolchain is built for all three hosts. Manual runs publish to the
rolling `xuantie-latest` release by default; tags named `xuantie-*` publish
to that tag. The release contains the `<toolchain>-<host>.tar.zst` packages,
their SHA-256 files, per-toolchain/host JSON metadata and a merged
`manifest.json`.

Stable manifest URL:

```
https://github.com/<owner>/<repo>/releases/download/xuantie-latest/manifest.json
```
