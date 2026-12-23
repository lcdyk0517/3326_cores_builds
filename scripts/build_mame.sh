#!/bin/bash
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
COMP_DIR="${ROOT_DIR}/mame"
OUTPUT_DIR="${ROOT_DIR}/output/mame"

source "${SDK_DIR}/environment-setup" aarch64 gcc13

cd "${COMP_DIR}"

# 不clean，增量编译
make -f Makefile.libretro \
    CC="${CC}" CXX="${CXX}" AR="${AR}" \
    LDFLAGS="${LDFLAGS}" \
    platform=unix \
    LIBRETRO_CPU=aarch64 \
    PTR64=1 \
    NOASM=1 \
    NOWERROR=1 \
    REGENIE=1 \
    PLATFORM=arm64 \
    SUBTARGET=tiny \
    -j2

# tiny版本输出文件名不同
SRC_NAME="mame_libretro.so"
[ -f "${COMP_DIR}/mametiny_libretro.so" ] && SRC_NAME="mametiny_libretro.so"

${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip --strip-unneeded "${COMP_DIR}/${SRC_NAME}"

mkdir -p "${OUTPUT_DIR}"
cp "${COMP_DIR}/${SRC_NAME}" "${OUTPUT_DIR}/mame_libretro.so"

echo "=== mame done ==="
ls -lh "${OUTPUT_DIR}/mame_libretro.so"
