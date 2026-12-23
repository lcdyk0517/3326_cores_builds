#!/bin/bash
# arqPSX 1.2.1 libretro cores for RK3326 (64-bit, a35-clang + RK3326 SDK
# headers/glibc, glibc 2.17/2.22). Source: Arqulation/arqPSX v1.2.1 with
# Arqulators pinned by the tag, plus patch/arqPSX-3326.patch (bilingual
# options). Builds arq_psx and arq_psx_archives.
# Output: ~/libretro/arqPSX-3326/out/64/
set -e
LIB=/home/lcdyk/libretro
HERE=$LIB/arqPSX-3326
SRC=${ARQPSX_SRC:-$HERE/src}
source "$LIB/scripts/common.sh" "$LIB"
require_sdk
setup_sdk_environment aarch64 >/dev/null
# Keep the host spirv-cross ExternalProject on host compiler/flags.
unset LDFLAGS CPPFLAGS CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH CMAKE_TOOLCHAIN_FILE
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
if ! git -C "$SRC" apply --check --reverse "$LIB/patch/arqPSX-3326.patch" >/dev/null 2>&1; then
    git -C "$SRC" apply "$LIB/patch/arqPSX-3326.patch"
fi
export CC=$LIB/scripts/a35-clang CXX=$LIB/scripts/a35-clang++ CFLAGS="-O3" CXXFLAGS="-O3"
rm -rf "$HERE/build-64-clang"
cmake -S "$SRC" -B "$HERE/build-64-clang" -DCMAKE_TOOLCHAIN_FILE="$SDK_DIR/cmake-toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER_ARG1=--rk3326-old-sdk -DCMAKE_CXX_COMPILER_ARG1=--rk3326-old-sdk
cmake --build "$HERE/build-64-clang" --target arq_psx_libretro arq_psx_archives_libretro -j"${JOBS:-4}"
mkdir -p "$HERE/out/64"
for c in arq_psx arq_psx_archives; do
    /usr/bin/llvm-strip-21 -o "$HERE/out/64/${c}_libretro.so" "$HERE/build-64-clang/${c}_libretro.so"
    cp "$SRC/libretro/${c}_libretro.info" "$HERE/out/64/"
done
file "$HERE"/out/64/*.so
md5sum "$HERE"/out/64/*.so
