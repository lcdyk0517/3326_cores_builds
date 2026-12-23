#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/mupen64plus-core"
OUTPUT_DIR="${ROOT_DIR}/output/opt/mupen64plus"
PATCH_DIR="${ROOT_DIR}/patch"

if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/mupen64plus/mupen64plus-core.git
fi

cd "${CORE_DIR}"

for pf in "${PATCH_DIR}"/mupen64plus-core*.patch; do
    [ -f "$pf" ] && git apply --check "$pf" 2>/dev/null && git apply "$pf" || true
done

setup_sdk_environment aarch64
SDK_LDFLAGS="${LDFLAGS}"
export CC="${CC} ${SDK_LDFLAGS}" CXX="${CXX} ${SDK_LDFLAGS}"

export CROSS_COMPILE="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-"
export HOST_CPU=aarch64
export SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

export CFLAGS="-mtune=cortex-a35 -flto=$(nproc) -fuse-linker-plugin \
-fPIC -I${SYSROOT}/usr/include"
export CXXFLAGS="${CXXFLAGS} ${CFLAGS}"
export LDFLAGS="${SDK_LDFLAGS} ${CFLAGS}"

make -C "projects/unix" clean || true
make -j$(nproc) -C "projects/unix" CROSS_COMPILE="${CROSS_COMPILE}" CC="${CC}" CXX="${CXX}" HOST_CPU=aarch64 \
    VULKAN=0 USE_GLES=1 NEW_DYNAREC=1 OPTFLAGS="-O3" V=1 PIE=1 ACCURATE_FPU=1 all

${CROSS_COMPILE}strip projects/unix/libmupen64plus.so.2.0.0

mkdir -p "${OUTPUT_DIR}"
cp projects/unix/libmupen64plus.so.2.0.0 "${OUTPUT_DIR}/"
cd "${OUTPUT_DIR}"
ln -sf libmupen64plus.so.2.0.0 libmupen64plus.so.2
ln -sf libmupen64plus.so.2.0.0 libmupen64plus.so

echo "=== mupen64plus-core done ==="
ls -lh "${OUTPUT_DIR}/libmupen64plus"*
