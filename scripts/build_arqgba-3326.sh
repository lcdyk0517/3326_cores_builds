#!/bin/bash
# arqGBA 2.4 libretro cores for RK3326: 64-bit (a35-clang, 3326 SDK sysroot)
# and 32-bit (armhf GCC 8.3), JIT on, with the dArkOS patches (zh options,
# EZ-Flash rumble). Output: ~/libretro/arqgba-3326/out/<arch>/arq_gba_libretro.so
set -e
LIB=/home/lcdyk/libretro
HERE=$LIB/arqgba-3326
SRC=${ARQGBA_SRC:-$HERE/src}
SDK=$LIB/rk3326-sdk-proper/gcc-aarch64/aarch64-linux-gnu/libc
AR64=$LIB/rk3326-sdk-proper/gcc-aarch64-9.2/bin/aarch64-none-linux-gnu-ar
RANLIB64=$LIB/rk3326-sdk-proper/gcc-aarch64-9.2/bin/aarch64-none-linux-gnu-ranlib
STRIP64=$LIB/rk3326-sdk-proper/gcc-aarch64-9.2/bin/aarch64-none-linux-gnu-strip
GCC32=$LIB/rk3326-sdk-proper/gcc-arm
SYS32=$GCC32/arm-linux-gnueabihf/libc
JOBS=${JOBS:-4}
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

cd "$SRC"
if [ ! -d arqulators/common ]; then
    GIT_CONFIG_GLOBAL=/dev/null git -c http.version=HTTP/1.1 -C "$SRC" submodule update --init --recursive --depth 1
fi
if ! git apply --check --reverse "$LIB/patch/arqgba-240-local.patch" >/dev/null 2>&1; then
    git apply "$LIB/patch/arqgba-240-local.patch"
fi

rm -rf build-3326-64 build-3326-32
cmake -S . -B build-3326-64 -G Ninja \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
    -DCMAKE_C_COMPILER=$LIB/scripts/a35-clang \
    -DCMAKE_C_COMPILER_ARG1=--rk3326-old-sdk \
    -DCMAKE_AR=$AR64 -DCMAKE_RANLIB=$RANLIB64 -DCMAKE_STRIP=$STRIP64 \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_FLAGS='-O3' \
    -DARQ_GBA_JIT=ON \
    -DZLIB_LIBRARY=$SDK/usr/lib/aarch64-linux-gnu/libz.so \
    -DZLIB_INCLUDE_DIR=$SDK/usr/include
ninja -C build-3326-64 -j"$JOBS" arq_gba_libretro

cmake -S . -B build-3326-32 -G Ninja \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=arm \
    -DCMAKE_C_COMPILER=/usr/bin/clang-21 \
    -DCMAKE_AR=/usr/bin/llvm-ar-21 \
    -DCMAKE_RANLIB=/usr/bin/llvm-ranlib-21 \
    -DCMAKE_STRIP=/usr/bin/llvm-strip-21 \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS="--target=arm-linux-gnueabihf --sysroot=$SYS32 --gcc-install-dir=$GCC32/lib/gcc/arm-linux-gnueabihf/8.3.0 -O2 -mcpu=cortex-a35 -mfpu=neon-fp-armv8 -mfloat-abi=hard" \
    -DCMAKE_SHARED_LINKER_FLAGS="-L$SYS32/usr/lib/arm-linux-gnueabihf -fuse-ld=lld" -DCMAKE_EXE_LINKER_FLAGS="-L$SYS32/usr/lib/arm-linux-gnueabihf -fuse-ld=lld" \
    -DARQ_GBA_JIT=ON -DARQULATORS_STATIC_ZLIB=ON
ninja -C build-3326-32 -j"$JOBS" arq_gba_libretro

mkdir -p "$HERE/out/64" "$HERE/out/32"
"$STRIP64" -o "$HERE/out/64/arq_gba_libretro.so" build-3326-64/arq_gba_libretro.so
/usr/bin/llvm-strip-21 -o "$HERE/out/32/arq_gba_libretro.so" build-3326-32/arq_gba_libretro.so
cp "$HERE/arq_gba_libretro.info" "$HERE/out/64/" 2>/dev/null || true
cp "$HERE/arq_gba_libretro.info" "$HERE/out/32/" 2>/dev/null || true
file "$HERE/out/64/arq_gba_libretro.so" "$HERE/out/32/arq_gba_libretro.so"
md5sum "$HERE/out/64/arq_gba_libretro.so" "$HERE/out/32/arq_gba_libretro.so"
