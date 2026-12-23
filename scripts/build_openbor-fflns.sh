#!/bin/bash
# Build openbor-fflns (https://github.com/AveyondFly/openbor-fflns.git) for
# RK3326 using the rk3326-sdk-proper toolchain. SDK is used read-only.
#
# Path: engine/Makefile with BUILD_LINUX=1 + command-line overrides.
#  - ARCHFLAGS: the LINUX block assumes x86_64 (-m64); we pass ARMv8-A tuning.
#  - BUILD_OPENGL/BUILD_LOADGL emptied: the device SDL2 is a fbdev/KMSDRM
#    build with no desktop GL, and the sysroot has no GL link libs. The engine
#    falls back to its software blit path (upstream supported configuration).
#  - LIBS fully replaced: sysroot ships runtime-only .so.N for
#    vorbis/ogg/vpx (no unversioned dev symlinks), so -l:libX.so.N is used.
#  - WEBM stays on: source/webmlib/vpx/ carries vendored libvpx v1.7.0 public
#    headers (runtime libvpx.so.5 = v1.7.0 is on the device); vidplay.c's
#    quoted #include "vpx/..." resolves to them without extra -I.
#  - SDL2_gfx is not in the sysroot; the SDL2 port only uses its framerate
#    manager, vendored as engine/sdl/SDL2_framerate.h (see patch dir).
#
# Source changes are tracked in patch/openbor-fflns-sdk-compat.patch.
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
SRC_DIR="${ROOT_DIR}/openbor-fflns"
OUT_DIR="${ROOT_DIR}/openbor-64"

cd "${ROOT_DIR}"

if [ ! -d "${SRC_DIR}" ]; then
    echo "Cloning openbor-fflns (depth 1)..."
    git clone --depth 1 https://github.com/AveyondFly/openbor-fflns.git
fi

cd "${SRC_DIR}"
if [ ! -f engine/sdl/SDL2_framerate.h ]; then
    echo "Applying patch/openbor-fflns-sdk-compat.patch..."
    git apply "${ROOT_DIR}/patch/openbor-fflns-sdk-compat.patch"
fi

cd engine

setup_sdk_environment aarch64

# 换编译开关后必须 clean，否则残留 .o 带着旧宏（如 -DWEBM）
make BUILD_LINUX=1 CC="$CC" STRIP="true" clean >/dev/null 2>&1 || true

make BUILD_LINUX=1 -j"$(nproc)" \
    CC="$CC" \
    STRIP="$STRIP OpenBOR.elf -o OpenBOR" \
    ARCHFLAGS="-march=armv8-a -mtune=cortex-a35 -fomit-frame-pointer" \
    BUILD_OPENGL= BUILD_LOADGL= \
    LIBRARIES="$SDKTARGETSYSROOT/usr/lib/aarch64-linux-gnu" \
    LIBS="-L$SDKTARGETSYSROOT/usr/lib/aarch64-linux-gnu -lSDL2 -lpthread -l:libvorbisfile.so.3 -l:libvorbis.so.0 -l:libogg.so.0 -l:libvpx.so.5 -lpng -lz -lm"

mkdir -p "${OUT_DIR}"
cp OpenBOR "${OUT_DIR}/."

echo "Done: ${OUT_DIR}/OpenBOR"
