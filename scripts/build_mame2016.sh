#!/bin/bash
# mame2016-libretro (MAME 0.174 libretro core) for RK3326 (r50h):
# 64-bit + 32-bit cross builds with rk3326-sdk-proper (SDK read-only).
#
# GENie-based build (Makefile.libretro wraps MAME's own makefile). Cross
# handling mirrors this Makefile's own Android block:
#  - CC/CXX/AR from the environment are auto-forwarded as OVERRIDE_*
#  - LIBRETRO_CPU / PTR64 forced per TARGET (host uname would claim
#    x86_64 and tag everything wrong)
#  - CROSS_BUILD=1 ARCHITECTURE= NOASM=1 PLATFORM=arm64|arm: the GENie
#    plumbing that keeps host tools (m68kmake ...) on the host compiler,
#    stops the x86 target hunt and disables x86 inline assembly
#  - FORCE_DRC_C_BACKEND=1: this MAME has no ARM recompiler backend, the
#    C backend is the supported route (same as the Android/iOS blocks)
#  - Target flags travel in ARCHOPTS/LDOPTS (MAME's channel); the SDK's
#    CFLAGS/LDFLAGS are unset so the host tools never see ARM flags.
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
SRC_DIR="${ROOT_DIR}/mame2016-libretro"
require_sdk

[ -d "${SRC_DIR}" ] || \
    git clone --depth 1 https://github.com/libretro/mame2016-libretro.git "${SRC_DIR}"

build_one() {
    local sdk_arch="$1" sysroot="$2" libretro_cpu="$3" genie_plat="$4" ptr64="$5" outdir="$6"
    (
        # GENie bootstrap first, on the bare host toolchain: its gmake
        # project picks CC/LD up from the environment and PATH, and the SDK
        # environment injects the cross tools there — a host tool then
        # links with the SDK's ld and dies on its own x86_64 emulation
        # flags ("unrecognised emulation mode: elf_x86_64"). Built here,
        # the main build finds it up to date and never rebuilds it.
        make -C "${SRC_DIR}/3rdparty/genie/build/gmake.linux" config=release -j"$(nproc)"

        HOST_PATH="${PATH}"
        setup_sdk_environment "${sdk_arch}"
        CROSS_CC="${CC}"
        CROSS_CXX="${CXX}"
        CROSS_AR="${AR}"
        ARCH_OPTS="${CFLAGS:-}"
        LD_OPTS="${LDFLAGS:-}"
        # Everything cross must reach GENie only through OVERRIDE_* (this
        # Makefile's forwarding channel — see its Android block). With
        # CC/CXX/AR/LD exported, MAME's own $(CC)/$(LD) stop being the host
        # toolchain: the host tools it builds AND RUNS (m68kmake ...) come
        # out as ARM binaries. Worse, the SDK bin dir sits first in PATH, so
        # even a plain host g++ finds the SDK's aarch64 ld and dies on its
        # own x86_64 emulation flags ("unrecognised emulation mode"). The
        # buildbot images never export any of this — that is the trick; the
        # cross compilers ride in OVERRIDE_* as absolute paths and need
        # nothing else from the environment.
        unset CC CXX AR LD CFLAGS CXXFLAGS LDFLAGS CPPFLAGS \
              COMPILER_PATH LIBRARY_PATH CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH
        export PATH="${HOST_PATH}"
        cd "${SRC_DIR}"
        make -f Makefile.libretro clean >/dev/null 2>&1 || true
        rm -rf build   # GENie project files embed PLATFORM/PTR64: regenerate
        # ANDROID_OVERRIDES is this Makefile's explicit argv injection
        # channel (PLATFLAGS += $(ANDROID_OVERRIDES)): the GENie plumbing
        # must reach the sub-make as literal arguments the way the Android
        # block sends it.
        make -f Makefile.libretro -j"$(nproc)" \
            platform=unix \
            LIBRETRO_CPU="${libretro_cpu}" PTR64="${ptr64}" \
            FORCE_DRC_C_BACKEND=1 \
            ANDROID_OVERRIDES="CROSS_BUILD=1 ARCHITECTURE= NOASM=1 PLATFORM=${genie_plat} ARCHOPTS=\"${ARCH_OPTS}\" LDOPTS=\"${LD_OPTS}\" OVERRIDE_CC=\"${CROSS_CC}\" OVERRIDE_CXX=\"${CROSS_CXX}\" OVERRIDE_AR=\"${CROSS_AR}\""
        "${STRIP}" mame2016_libretro.so
        mkdir -p "${ROOT_DIR}/output/${outdir}"
        cp -p mame2016_libretro.so "${ROOT_DIR}/output/${outdir}/"
    )
}

echo "=== mame2016 64-bit (arm64) ==="
build_one aarch64 "${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc" aarch64 arm64 1 64

echo "=== mame2016 32-bit (arm) ==="
build_one arm "${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc" arm arm 0 32

echo "=== done ==="
ls -la "${ROOT_DIR}/output/64/mame2016_libretro.so" "${ROOT_DIR}/output/32/mame2016_libretro.so"
