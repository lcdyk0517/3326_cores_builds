#!/bin/bash
# mame2015-libretro (MAME 0.160 libretro core) for RK3326 (r50h):
# 64-bit + 32-bit cross builds with rk3326-sdk-proper (SDK read-only).
#
# Cross notes vs a native unix build:
#  - The Makefile detects PTR64 and the ARM defines from the HOST uname.
#    On an x86_64 host that mis-tags the 32-bit target as 64-bit and never
#    adds the aarch64 block's defines. PTR64 is forced per target on the
#    make command line (it feeds DEFS += -DPTR64), the two ARM defines ride
#    along in CFLAGS from the environment, and FORCE_DRC_C_BACKEND is set
#    as a make variable (cpu.mak gates on the variable, not the macro) to
#    select the C DRC backend instead of the x86 emitters.
#  - The unix block derives CC and LD from CXX (CC := $(CXX), LD := $(CXX)),
#    so exporting the cross CXX carries the whole toolchain through; the
#    LDFLAGS environment is wiped by the Makefile, so --sysroot is appended
#    to CC/CXX strings where it survives to the link line.
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
SRC_DIR="${ROOT_DIR}/mame2015-libretro"
require_sdk

[ -d "${SRC_DIR}" ] || \
    git clone --depth 1 https://github.com/libretro/mame2015-libretro.git "${SRC_DIR}"

build_one() {
    local sdk_arch="$1" sysroot="$2" ptr64="$3" outdir="$4"
    (
        setup_sdk_environment "${sdk_arch}"
        export CC="${CC} ${LDFLAGS}"
        export CXX="${CXX} ${LDFLAGS}"
        export CFLAGS="${CFLAGS:-} -DSDLMAME_NO64BITIO -DSDLMAME_ARM"
        cd "${SRC_DIR}"
        make clean >/dev/null 2>&1 || true
        # REALCC: the 3rdparty C libs are compiled with it (defaults to the
        #   host gcc); point it at the cross compiler.
        # FORCE_DRC_C_BACKEND: a MAKE variable (cpu.mak) — set, it skips the
        #   -DNATIVE_DRC=drcbe_x86/x64 pick (host-uname driven, x86-only
        #   emitters) and the C backend becomes the only one, which is the
        #   supported route for non-x86 targets. Passing it as -D does not
        #   work: cpu.mak tests the make variable.
        make -j"$(nproc)" platform=unix PTR64="${ptr64}" TARGET=mame \
             REALCC="$CC" FORCE_DRC_C_BACKEND=1
        "${STRIP}" mame2015_libretro.so
        mkdir -p "${ROOT_DIR}/output/${outdir}"
        cp -p mame2015_libretro.so "${ROOT_DIR}/output/${outdir}/"
    )
}

echo "=== building 64-bit (PTR64=1) ==="
build_one aarch64 "${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc" 1 64

echo "=== building 32-bit (PTR64=0) ==="
build_one arm "${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc" 0 32

echo "=== done ==="
ls -la "${ROOT_DIR}/output/64/mame2015_libretro.so" "${ROOT_DIR}/output/32/mame2015_libretro.so"
