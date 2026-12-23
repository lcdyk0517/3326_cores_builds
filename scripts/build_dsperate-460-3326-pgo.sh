#!/bin/bash
# DSpearate 4.6.0 PGO build for the dArkOS (trixie, glibc 2.38) layer.
# GCC 13.3 cross (sdl2_xbuild sysroot) + upstream committed PGO profile
# pgo/aarch64 (fingerprint matches with no DSPERATE_TUNE) + LTO.
# Source: ~/libretro/dsperate-460-3326/src (v4.6.0 + dsperate-3326 patch).
# TMPDIR must be on /home: WSL /tmp tmpfs fills during the LTO link.
# Output: build/aarch64-pgo/src/frontend/sdl/dsperate
set -e
LIB=/home/lcdyk/libretro
HERE=$LIB/dsperate-460-3326
SRC=${DSPERATE_SRC:-$HERE/src}
VULKAN=${DSPERATE_VULKAN_INCLUDE:-$LIB/build-deps/vulkan-headers/include}
export PKG_CONFIG_SYSROOT_DIR=/home/lcdyk/sdl2_xbuild/sysroot
export PKG_CONFIG_LIBDIR=/home/lcdyk/sdl2_xbuild/sysroot/usr/lib/aarch64-linux-gnu/pkgconfig:/home/lcdyk/sdl2_xbuild/sysroot/usr/share/pkgconfig
export PKG_CONFIG_PATH=$PKG_CONFIG_LIBDIR
if [ ! -f "$SRC/src/frontend/sdl/cjk_font.cpp" ]; then
    patch -p1 -d "$SRC" < "$LIB/patch/dsperate-3326-v4.6.0.diff"
fi
rm -rf "$HERE/build/aarch64-pgo"
cmake -S "$SRC" -B "$HERE/build/aarch64-pgo" -G "Unix Makefiles" \
    -DCMAKE_TOOLCHAIN_FILE=/home/lcdyk/rk3566_core_builds/scripts/toolchains/dsperate-aarch64-gcc13.3.cmake \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON \
    -DDSPERATE_VERSION=4.6.0 \
    -DDSPERATE_PGO=use -DDSPERATE_PGO_DIR="$SRC/pgo/aarch64" -DDSPERATE_PGO_STRICT=OFF \
    -DDSPERATE_VULKAN_INCLUDE="$VULKAN" \
    -DDSPERATE_TESTS=OFF -DDSPERATE_HEADLESS=OFF -DDSPERATE_WAYLAND=OFF
mkdir -p /home/lcdyk/tmp-lto
TMPDIR=/home/lcdyk/tmp-lto cmake --build "$HERE/build/aarch64-pgo" -j"${JOBS:-4}"
OUT="$HERE/build/aarch64-pgo/src/frontend/sdl/dsperate"
/usr/bin/aarch64-linux-gnu-strip --strip-unneeded "$OUT"
file "$OUT"
md5sum "$OUT"
