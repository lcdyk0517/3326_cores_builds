#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/mupen64plus-core"
ensure_mupen_api
COMP_DIR="${ROOT_DIR}/mupen64plus-rsp-hle"
OUTPUT_DIR="${ROOT_DIR}/output/opt/mupen64plus"
PATCH_DIR="${ROOT_DIR}/patch"

if [ ! -d "${COMP_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/mupen64plus/mupen64plus-rsp-hle.git
fi

cd "${COMP_DIR}"

for pf in "${PATCH_DIR}"/mupen64plus-rsp-hle*.patch; do
    [ -f "$pf" ] && git apply --check "$pf" 2>/dev/null && git apply "$pf" || true
done

setup_sdk_environment aarch64
SDK_LDFLAGS="${LDFLAGS}"
export CC="${CC} ${SDK_LDFLAGS}" CXX="${CXX} ${SDK_LDFLAGS}"

export CROSS_COMPILE="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-"
export HOST_CPU=aarch64
export SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

export CFLAGS="-Ofast -pipe -march=armv8-a+crc+simd -mtune=cortex-a35 -mcpu=cortex-a35 \
-U_FORTIFY_SOURCE -fno-stack-protector -fno-stack-clash-protection \
-ftree-vectorize -fdata-sections -ffunction-sections -fno-ident \
-fno-unwind-tables -fno-asynchronous-unwind-tables \
-fno-math-errno -funsafe-math-optimizations -fomit-frame-pointer \
-ffast-math -fcommon -flto=$(nproc) -fuse-linker-plugin \
-fPIC -I${SYSROOT}/usr/include -I${CORE_DIR}/src/api"
export CXXFLAGS="${CXXFLAGS} ${CFLAGS}"
export LDFLAGS="${SDK_LDFLAGS} ${CFLAGS}"

_OPTS="USE_GLES=1 NEW_DYNAREC=1 OPTFLAGS=\"-Ofast\" V=1 PIE=1"

make -C "projects/unix" clean || true
make -j$(nproc) -C "projects/unix" CROSS_COMPILE="${CROSS_COMPILE}" CC="${CC}" CXX="${CXX}" HOST_CPU=aarch64 \
    USE_GLES=1 NEW_DYNAREC=1 OPTFLAGS="-Ofast" V=1 PIE=1 \
    APIDIR="${CORE_DIR}/src/api" all

${CROSS_COMPILE}strip projects/unix/mupen64plus-rsp-hle.so

mkdir -p "${OUTPUT_DIR}"
cp projects/unix/mupen64plus-rsp-hle.so "${OUTPUT_DIR}/"

echo "=== mupen64plus-rsp-hle done ==="
ls -lh "${OUTPUT_DIR}/mupen64plus-rsp-hle.so"
