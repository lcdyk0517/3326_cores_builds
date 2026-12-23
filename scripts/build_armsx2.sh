#!/bin/bash
# ARMSX2 (PS2) SDL frontend for RK3326, upgraded to 3.0.2 with the 3562 patch.
# Keeps the 3326 packaging: native + glibc-2.42 variants, resources and template.
set -e
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
PATCH_FILE="${ROOT_DIR}/patch/armsx2.patch"
TAG=3.0.3
SRC="${ARMSX2_SRC:-${ROOT_DIR}/armsx2}"
TOOLCHAIN="${ARMSX2_TOOLCHAIN:-${HOME}/sdl2_xbuild}"
SYSROOT="${ARMSX2_SYSROOT:-${TOOLCHAIN}/sysroot}"
SDL3_DIR="${SDL3_DIR:-${TOOLCHAIN}/sdl3variants/src/norotate/build64}"
RA_OVERLAY="${TOOLCHAIN}/ra_overlay"
OUT="${ROOT_DIR}/output/opt/armsx2"
GLIBC242="${GLIBC242_DIR:-/opt/glibc-2.42}"
W="$ROOT_DIR/scripts"
JOBS=${JOBS:-4}

[ -x "${W}/a35-clang" ] || { echo "missing ${W}/a35-clang" >&2; exit 1; }
if [ ! -d "${SRC}" ]; then
    mkdir -p "$(dirname "$SRC")"
    git clone --recursive https://github.com/ARMSX2/ARMSX2.git "${SRC}"
fi
cd "${SRC}"
git fetch --tags --depth 1 origin "${TAG}" 2>/dev/null || true
git checkout -f "${TAG}"
git submodule update --init --recursive --depth 1 || true
git reset --hard HEAD
git clean -fdx -e build-handheld
git apply "$PATCH_FILE"

export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
cmake -G Ninja -B build-handheld -S "$SRC" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
    -DCMAKE_C_COMPILER="$W/a35-clang" -DCMAKE_CXX_COMPILER="$W/a35-clang++" \
    -DCMAKE_C_FLAGS='-I/home/lcdyk/sdl2_xbuild/ra_overlay/usr/include -flto=thin' \
    -DCMAKE_CXX_FLAGS='-I/home/lcdyk/sdl2_xbuild/ra_overlay/usr/include -flto=thin -DARMSX2_BUILD_TAG=\"-3326-3.0.3-maxperf-lto3\"' \
    -DCMAKE_EXE_LINKER_FLAGS="-fuse-ld=/usr/bin/ld.lld-21 -Wl,--gc-sections -Wl,--thinlto-jobs=$JOBS" \
    -DCMAKE_SHARED_LINKER_FLAGS="-fuse-ld=/usr/bin/ld.lld-21 -Wl,--gc-sections" \
    -DCMAKE_PREFIX_PATH="${RA_OVERLAY}/usr;${SDL3_DIR}" \
    -DSDL3_DIR="${SDL3_DIR}" \
    -DSHADERC_LIBRARY="${SYSROOT}/usr/lib/aarch64-linux-gnu/libshaderc.so" \
    -DCMAKE_FIND_ROOT_PATH="${SYSROOT};${RA_OVERLAY}/usr" \
    -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
    -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
    -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH \
    -DENABLE_SDL_FRONTEND=ON -DENABLE_QT_UI=OFF -DPACKAGE_MODE=OFF \
    -DUSE_VULKAN=ON -DUSE_OPENGL=ON -DX11_API=OFF -DWAYLAND_API=OFF \
    -DUSE_BACKTRACE=OFF -DHOST_PAGE_SIZE=4096 -DHOST_CACHE_LINE_SIZE=64
ninja -C build-handheld -j"$JOBS" armsx2-sdl

rm -rf "${OUT}/bin"
mkdir -p "${OUT}/bin"
cp -a build-handheld/bin/armsx2-sdl "${OUT}/bin/"
cp -a build-handheld/bin/resources "${OUT}/bin/resources"
# dArkOS extras: the hand-translated zh-CN .ts/.tsv, CJK fonts and patches.zip.
cp -a "${ROOT_DIR}/scripts/armsx2-defaults/resources-extra/." "${OUT}/bin/resources/"
/usr/bin/aarch64-linux-gnu-strip --strip-unneeded "${OUT}/bin/armsx2-sdl"
patchelf --set-rpath "/opt/armsx2/lib" "${OUT}/bin/armsx2-sdl"
cp "${OUT}/bin/armsx2-sdl" "${OUT}/bin/armsx2-sdl.glibc242"
patchelf --set-interpreter "${GLIBC242}/64/lib/ld-linux-aarch64.so.1" \
    --force-rpath --set-rpath "/opt/armsx2/lib:${GLIBC242}/64/lib:/usr/lib/aarch64-linux-gnu:/lib/aarch64-linux-gnu" \
    "${OUT}/bin/armsx2-sdl.glibc242"
cp "${ROOT_DIR}/scripts/armsx2-defaults/PCSX2.ini.template" "${OUT}/PCSX2.ini.template"
echo "ARMSX2 3326 built in ${OUT}"
md5sum "${OUT}/bin/armsx2-sdl"
