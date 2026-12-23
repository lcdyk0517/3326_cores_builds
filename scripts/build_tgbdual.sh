#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="tgbdual-libretro"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
require_sdk
COMMIT="bf816b096f1dca55ea805337d7c9e78d6b98d839"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 https://github.com/libretro/${CORE_NAME}.git
fi

ABS_PATCH="$(cd "$(dirname "${PATCH_FILE}")" && pwd)/$(basename "${PATCH_FILE}")"

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}"
git checkout FETCH_HEAD
git reset --hard FETCH_HEAD

if [ -f "${ABS_PATCH}" ]; then
    echo "Applying patch..."
    patch -p1 < "${ABS_PATCH}" 2>/dev/null || true
fi

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

build_tgbdual() {
    local arch=$1
    local platform=$2
    local output_sub=$3

    echo "=== Building ${output_sub}-bit (${arch}) ==="
    make clean 2>/dev/null || true

    setup_sdk_environment "${arch}"
    make platform=${platform} -j$(nproc)

    mv tgbdual_libretro.so "${OUTPUT_DIR}/${output_sub}/"
}

build_tgbdual "aarch64" "rk3326" "64"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/"