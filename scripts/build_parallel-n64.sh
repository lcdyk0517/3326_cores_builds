#!/bin/bash
set -e

ROOT_DIR="$1"
CORE_NAME="parallel-n64"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
COMMIT="f8605345e13c018a30c8f4ed03c05d8fc8f70be8"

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

mkdir -p "${OUTPUT_DIR}/32"

build_parallel_n64() {
    local arch=$1
    local platform=$2
    local output_sub=$3

    echo "=== Building ${output_sub}-bit (${arch}) ==="
    find . -name "*.o" -delete

    source "${SDK_DIR}/environment-setup" "${arch}"
    make platform=${platform} -j$(nproc)

    mv parallel_n64_libretro.so "${OUTPUT_DIR}/${output_sub}/"
}

build_parallel_n64 "arm" "Odroidgoa" "32"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/32/"