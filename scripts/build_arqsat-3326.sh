#!/bin/bash
# arqSAT 1.0 libretro core for RK3326 (64-bit, a35-clang + RK3326 SDK
# headers/glibc). Source: Arqulation/arqSAT v1.0 with the Arqulators commit it
# pins, plus patch/arqSAT-3326.patch (bilingual options).
# Output: ~/libretro/arqSAT-3326/out/64/arq_sat_libretro.so
set -e
LIB=/home/lcdyk/libretro
HERE=$LIB/arqSAT-3326
SRC=${ARQSAT_SRC:-$HERE/src}
source "$LIB/scripts/common.sh" "$LIB"
require_sdk
setup_sdk_environment aarch64 >/dev/null
if ! patch -p1 --dry-run -R -d "$SRC" < "$LIB/patch/arqSAT-3326.patch" >/dev/null 2>&1; then
    patch -p1 -d "$SRC" < "$LIB/patch/arqSAT-3326.patch"
fi
export CC=$LIB/scripts/a35-clang CXX=$LIB/scripts/a35-clang++ CFLAGS="-O3" CXXFLAGS="-O3"
rm -rf "$HERE/build-64-clang"
cmake -S "$SRC" -B "$HERE/build-64-clang" -DCMAKE_TOOLCHAIN_FILE="$SDK_DIR/cmake-toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER_ARG1=--rk3326-old-sdk -DCMAKE_CXX_COMPILER_ARG1=--rk3326-old-sdk
cmake --build "$HERE/build-64-clang" --target arq_sat_libretro -j"${JOBS:-4}"
mkdir -p "$HERE/out/64"
/usr/bin/llvm-strip-21 -o "$HERE/out/64/arq_sat_libretro.so" "$HERE/build-64-clang/arq_sat_libretro.so"
cp "$SRC/libretro/arq_sat_libretro.info" "$HERE/out/64/"
file "$HERE/out/64/arq_sat_libretro.so"
md5sum "$HERE/out/64/arq_sat_libretro.so"
