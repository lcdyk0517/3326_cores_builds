#!/bin/bash
# arqN64 1.7 libretro core for RK3326 (64-bit, RK3326 SDK GCC, glibc 2.17/2.27).
# Source: Arqulation/arqN64 v1.7 with Arqulators pinned by the tag, plus
# patch/arqN64-3326.patch (bilingual options, armhf-safe multiply/NEON, GCC 8
# stdc++fs). Output: ~/libretro/arqN64-3326/out/64/arq_n64_libretro.so
set -e
LIB=/home/lcdyk/libretro
HERE=$LIB/arqN64-3326
SRC=${ARQN64_SRC:-$HERE/src}
source "$LIB/scripts/common.sh" "$LIB"
require_sdk
setup_sdk_environment aarch64 >/dev/null
# Keep the host spirv-cross ExternalProject on host compiler/flags.
unset LDFLAGS CPPFLAGS CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH CMAKE_TOOLCHAIN_FILE
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
if ! git -C "$SRC" apply --check --reverse "$LIB/patch/arqN64-3326.patch" >/dev/null 2>&1; then
    git -C "$SRC" apply "$LIB/patch/arqN64-3326.patch"
fi
rm -rf "$HERE/build-64"
cmake -S "$SRC" -B "$HERE/build-64" -DCMAKE_TOOLCHAIN_FILE="$SDK_DIR/cmake-toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release -DARQ_N64_TUNE=OFF -DARQ_N64_APP=OFF
cmake --build "$HERE/build-64" --target arq_n64_libretro -j"${JOBS:-4}"
mkdir -p "$HERE/out/64"
"$SDK_DIR/gcc-aarch64/bin/aarch64-linux-gnu-strip" -o "$HERE/out/64/arq_n64_libretro.so" "$HERE/build-64/arq_n64_libretro.so"
cp "$SRC/libretro/arq_n64_libretro.info" "$HERE/out/64/"
file "$HERE/out/64/arq_n64_libretro.so"
md5sum "$HERE/out/64/arq_n64_libretro.so"
