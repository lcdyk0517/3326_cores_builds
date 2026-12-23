#!/bin/bash
# DSpearate 4.6.0 standalone NDS emulator for RK3326 (aarch64, RK3326 SDK
# GCC 8.3, glibc 2.17/2.27). Source: beebono/DSperate tag v4.6.0 with
# patch/dsperate-3326-v4.6.0.diff (Chinese menu font/i18n and GCC 8
# Threads/stdc++fs compatibility, carried from the 4.6.0 local patch set).
# Output: ~/libretro/dsperate-460-3326/build/aarch64/src/frontend/sdl/dsperate
set -e
LIB=/home/lcdyk/libretro
HERE=$LIB/dsperate-460-3326
SRC=${DSPERATE_SRC:-$HERE/src}
VULKAN=${DSPERATE_VULKAN_INCLUDE:-$LIB/build-deps/vulkan-headers/include}
source "$LIB/scripts/common.sh" "$LIB"
require_sdk
if [ ! -f "$SRC/src/frontend/sdl/cjk_font.cpp" ]; then
    patch -p1 -d "$SRC" < "$LIB/patch/dsperate-3326-v4.6.0.diff"
fi
if [ ! -f "$VULKAN/vulkan/vulkan.h" ]; then
    mkdir -p "$VULKAN"
    cp -a /home/lcdyk/sdl2_xbuild/sysroot/usr/include/vulkan "$VULKAN/"
    [ -d /home/lcdyk/sdl2_xbuild/sysroot/usr/include/vk_video ] && cp -a /home/lcdyk/sdl2_xbuild/sysroot/usr/include/vk_video "$VULKAN/"
fi
setup_sdk_environment aarch64 >/dev/null
export LDFLAGS="--sysroot=${SDKTARGETSYSROOT} -L${SDKTARGETSYSROOT}/usr/lib/aarch64-linux-gnu -L${SDKTARGETSYSROOT}/lib/aarch64-linux-gnu"
rm -rf "$HERE/build/aarch64"
cmake -S "$SRC" -B "$HERE/build/aarch64" -G "Unix Makefiles" \
    -DCMAKE_TOOLCHAIN_FILE="$SDK_DIR/cmake-toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON \
    -DDSPERATE_VERSION=4.6.0 \
    -DDSPERATE_TUNE="-mcpu=cortex-a35 -march=armv8-a+crc" \
    -DDSPERATE_VULKAN_INCLUDE="$VULKAN" \
    -DDSPERATE_TESTS=OFF -DDSPERATE_HEADLESS=OFF -DDSPERATE_WAYLAND=OFF -DDSPERATE_PGO=OFF
cmake --build "$HERE/build/aarch64" -j"${JOBS:-4}"
OUT="$HERE/build/aarch64/src/frontend/sdl/dsperate"
"$SDK_DIR/gcc-aarch64/bin/aarch64-linux-gnu-strip" --strip-unneeded "$OUT"
file "$OUT"
md5sum "$OUT"
