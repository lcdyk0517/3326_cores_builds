#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="mame2003-plus-libretro"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/mame2003-plus.patch"
require_sdk
COMMIT="5bbb84086c548a0ee0738f0b38966d7d4a5ff946"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/libretro/${CORE_NAME}.git
fi

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}" 2>/dev/null || true
git checkout "${COMMIT}" 2>/dev/null || true
git reset --hard HEAD
git clean -fd

ABS_PATCH="$(cd "$(dirname "${PATCH_FILE}")" && pwd)/$(basename "${PATCH_FILE}")"
if [ -f "${ABS_PATCH}" ]; then
    echo "Applying patch..."
    git apply "${ABS_PATCH}"
fi

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

build_mame2003() {
    local arch=$1
    local platform=$2
    local output_sub=$3

    echo "=== Building ${output_sub}-bit ==="
    make clean 2>/dev/null || true

    setup_sdk_environment "${arch}"
    make platform=${platform} -j$(nproc)

    mkdir -p "${OUTPUT_DIR}/${output_sub}"
    mv mame2003_plus_libretro.so "${OUTPUT_DIR}/${output_sub}/mame2003_plus_libretro.so"
}

build_mame2003 "aarch64" "rk3326" "64"
build_mame2003 "arm" "rk3326-armhf" "32"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/mame2003_plus_libretro.so" "${OUTPUT_DIR}/32/mame2003_plus_libretro.so"
