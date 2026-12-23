#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="gpsp"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
require_sdk
COMMIT="5b6e751f4abf368509146cd143c949c1946ac1ae"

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

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

build_gpsp() {
    local arch=$1
    local platform=$2
    local output_sub=$3

    echo "=== Building ${output_sub}-bit (${arch}) ==="
    make clean

    setup_sdk_environment "${arch}"
    setup_sdk_link_flags "${SDKTARGETSYSROOT}" "${SDK_MULTIARCH}"
    make platform=${platform} LDFLAGS="${LDFLAGS}" -j$(nproc)

    mv gpsp_libretro.so "${OUTPUT_DIR}/${output_sub}/"
}

build_gpsp "aarch64" "rk3326" "64"
build_gpsp "arm" "rk3326-armhf" "32"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/" "${OUTPUT_DIR}/32/"