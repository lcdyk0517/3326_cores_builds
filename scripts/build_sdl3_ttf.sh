#!/bin/bash
# SDL3_ttf 3.2.2 for RK3326 (r50h) on ArkOS, adapted from ROCKNIX's SDL3_ttf
# package.mk (PKG_VERSION=3.2.2, sha256 verified at download time).
#
# ArkOS-specific deltas vs the ROCKNIX recipe:
#  - Freetype found by explicit cache vars (FindFreetype cannot search the
#    cross sysroot on its own)
#  - HarfBuzz/FriBidi off (sysroot has runtime libs but no headers; complex
#    text shaping is not needed for game/UI text)
#  - Vendored third-party libs off (release tarball ships none)
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
SRC_DIR="${ROOT_DIR}/SDL3_ttf-3.2.2"
BUILD_DIR="${ROOT_DIR}/SDL3_ttf-build-aarch64"
STAGE_DIR="${ROOT_DIR}/output/sdl3-ttf-stage"
require_sdk
SDL3_STAGE="${SDL3_STAGE:-${ROOT_DIR}/output/sdl3-stage/usr}"

ensure_git_source "${SRC_DIR}" https://github.com/libsdl-org/SDL_ttf.git release-3.2.2
if [ ! -d "${SDL3_STAGE}/lib/cmake/SDL3" ]; then
    SDL3_STAGE="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr"
fi
[ -d "${SDL3_STAGE}/lib/cmake/SDL3" ] || {
    echo "Build the SDL3 SDK installation with ./build.sh hypseus, or set SDL3_STAGE to an SDL3 installation prefix." >&2
    exit 1
}

setup_sdk_environment aarch64
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
export PKG_CONFIG_LIBDIR="${SYSROOT}/usr/lib/aarch64-linux-gnu/pkgconfig:${SYSROOT}/usr/share/pkgconfig"
export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"

cmake -S "${SRC_DIR}" -B "${BUILD_DIR}" -G "Unix Makefiles" \
  -DCMAKE_SYSTEM_NAME=Linux \
  -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr \
  -DBUILD_SHARED_LIBS=ON \
  -DSDL3_DIR="${SDL3_STAGE}/lib/cmake/SDL3" \
  -DSDLTTF_VENDORED=OFF \
  -DSDLTTF_HARFBUZZ=OFF \
  -DSDLTTF_FRIBIDI=OFF \
  -DSDLTTF_SAMPLES=OFF \
  -DSDLTTF_WERROR=OFF \
  -DFREETYPE_INCLUDE_DIR_ft2build="${SYSROOT}/usr/include/freetype2" \
  -DFREETYPE_INCLUDE_DIR_freetype2="${SYSROOT}/usr/include/freetype2" \
  -DFREETYPE_LIBRARY="${SYSROOT}/usr/lib/aarch64-linux-gnu/libfreetype.so"

make -C "${BUILD_DIR}" -j"$(nproc)"

rm -rf "${STAGE_DIR}"
make -C "${BUILD_DIR}" install DESTDIR="${STAGE_DIR}"

echo "=== staged at ${STAGE_DIR} ==="
find "${STAGE_DIR}" -name 'libSDL3_ttf*' | head
