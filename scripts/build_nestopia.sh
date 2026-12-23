#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="nestopia"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
require_sdk
COMMIT="d0f461cee801c509748606e91c8ff0563ef62cd6"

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
git apply "${ABS_PATCH}"

cd libretro

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

build_nestopia() {
    local arch=$1
    local platform=$2
    local output_sub=$3

    echo "=== Building ${output_sub}-bit (${arch}) ==="
    make clean

    setup_sdk_environment "${arch}"
    make platform=${platform} -j$(nproc)

    mv nestopia_libretro.so "${OUTPUT_DIR}/${output_sub}/"
}

build_nestopia "aarch64" "rk3326" "64"
build_nestopia "arm" "rk3326-armhf" "32"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/" "${OUTPUT_DIR}/32/"