#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/mupen64plus-core"
ensure_mupen_api
COMP_DIR="${ROOT_DIR}/mupen64plus-video-GlideN64"
OUTPUT_DIR="${ROOT_DIR}/output/opt/mupen64plus"
PATCH_DIR="${ROOT_DIR}/patch"

if [ ! -d "${COMP_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --recursive https://github.com/gonetz/GLideN64.git mupen64plus-video-GlideN64
fi

cd "${COMP_DIR}"

for pf in "${PATCH_DIR}"/mupen64plus-video-gliden64*.patch; do
    [ -f "$pf" ] && git apply --check "$pf" 2>/dev/null && git apply "$pf" || true
done

setup_sdk_environment aarch64
SDK_LDFLAGS="${LDFLAGS}"
# The SDK CMake toolchain expects executable paths in CC/CXX.
# Linker flags are supplied through CMAKE_*_LINKER_FLAGS below.

export CROSS_COMPILE="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-"
export HOST_CPU=aarch64
export SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

export CFLAGS="-mtune=cortex-a35 -fuse-linker-plugin -fPIC -I${SYSROOT}/usr/include"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="${SDK_LDFLAGS} -L${SYSROOT}/usr/lib/aarch64-linux-gnu"

# Run getRevision.sh if it exists
[ -f ./src/getRevision.sh ] && bash ./src/getRevision.sh || true

rm -rf projects/cmake
mkdir -p projects/cmake

cmake -DNOHQ=On -DCRC_ARMV8=Off -DCRC_NEON=On -DEGL=ON -DNEON_OPT=On -DMUPENPLUSAPI=On \
    -DMUPENPLUSAPI_DIR="${CORE_DIR}/src/api" \
    -DCMAKE_C_COMPILER="$(sdk_compiler aarch64-linux-gnu-gcc)" \
    -DCMAKE_CXX_COMPILER="$(sdk_compiler aarch64-linux-gnu-g++)" \
    -DCMAKE_SYSROOT="${SYSROOT}" \
    -DCMAKE_C_FLAGS="-march=armv8-a+crc -mtune=cortex-a35 -fuse-linker-plugin -fPIC -I${SYSROOT}/usr/include" \
    -DCMAKE_CXX_FLAGS="-march=armv8-a+crc -mtune=cortex-a35 -fuse-linker-plugin -fPIC -I${SYSROOT}/usr/include" \
    -DCMAKE_EXE_LINKER_FLAGS="${LDFLAGS}" \
    -DCMAKE_SHARED_LINKER_FLAGS="${LDFLAGS}" \
    -DCMAKE_BUILD_TYPE=Release \
    -S src -B projects/cmake

make -j$(nproc) -C "projects/cmake" V=1

${CROSS_COMPILE}strip projects/cmake/plugin/Release/mupen64plus-video-GLideN64.so

mkdir -p "${OUTPUT_DIR}"
cp projects/cmake/plugin/Release/mupen64plus-video-GLideN64.so "${OUTPUT_DIR}/"

echo "=== mupen64plus-video-GLideN64 done ==="
ls -lh "${OUTPUT_DIR}/mupen64plus-video-GLideN64.so"
