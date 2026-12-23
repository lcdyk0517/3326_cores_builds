#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/mupen64plus-core"
ensure_mupen_api
COMP_DIR="${ROOT_DIR}/mupen64plus-video-glide64mk2"
OUTPUT_DIR="${ROOT_DIR}/output/opt/mupen64plus"
PATCH_DIR="${ROOT_DIR}/patch"

if [ ! -d "${COMP_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/mupen64plus/mupen64plus-video-glide64mk2.git
fi

cd "${COMP_DIR}"

for pf in "${PATCH_DIR}"/mupen64plus-video-glide64mk2*.patch; do
    [ -f "$pf" ] && git apply --check "$pf" 2>/dev/null && git apply "$pf" || true
done

setup_sdk_environment aarch64
SDK_LDFLAGS="${LDFLAGS}"
export CC="${CC} ${SDK_LDFLAGS}" CXX="${CXX} ${SDK_LDFLAGS}"

export CROSS_COMPILE="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-"
export HOST_CPU=aarch64
export SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

SDL2_CONFIG="${SYSROOT}/usr/bin/sdl2-config"
SDL_CFLAGS_RAW="$(${SDL2_CONFIG} --cflags)"
export SDL_CFLAGS="${SDL_CFLAGS_RAW//\/usr\/include/${SYSROOT}\/usr\/include}"
export SDL_LDLIBS="$(${SDL2_CONFIG} --libs)"


# SDK SDL_config.h is generic; this recipe explicitly selects its GLES2 backend.
export CFLAGS="-DSDL_VIDEO_OPENGL_ES2=1 -mtune=cortex-a35 -fuse-linker-plugin \
-fPIC -I${SYSROOT}/usr/include -I${CORE_DIR}/src/api"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="${SDK_LDFLAGS} -L${SYSROOT}/usr/lib/aarch64-linux-gnu"

make -C "projects/unix" clean || true
make -j$(nproc) -C "projects/unix" CROSS_COMPILE="${CROSS_COMPILE}" CC="${CC}" CXX="${CXX}" HOST_CPU=aarch64 \
    USE_GLES=1 NEW_DYNAREC=1 OPTFLAGS="-O3" V=1 PIE=1 \
    SDL_CFLAGS="${SDL_CFLAGS}" SDL_LDLIBS="${SDL_LDLIBS}" \
    PKG_CONFIG="${PKG_CONFIG}" NOASM=1 \
    LOADLIBES="-lstdc++fs" \
    APIDIR="${CORE_DIR}/src/api" all

${CROSS_COMPILE}strip projects/unix/mupen64plus-video-glide64mk2.so

mkdir -p "${OUTPUT_DIR}"
cp projects/unix/mupen64plus-video-glide64mk2.so "${OUTPUT_DIR}/"

echo "=== mupen64plus-video-glide64mk2 done ==="
ls -lh "${OUTPUT_DIR}/mupen64plus-video-glide64mk2.so"
