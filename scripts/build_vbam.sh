#!/bin/bash
set -e

ROOT_DIR="$1"
CORE_NAME="vbam-libretro"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
SDK_DIR="${ROOT_DIR}/rk3326-sdk"
COMMIT="e8b2875d6cad10fc3c7c9f57bb5f1acc324d7c10"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 https://github.com/libretro/${CORE_NAME}.git
fi

ABS_PATCH="$(cd "$(dirname "${PATCH_FILE}")" && pwd)/$(basename "${PATCH_FILE}")"

cd "${CORE_DIR}/src/libretro"
git -C "${CORE_DIR}" fetch --depth 1 origin "${COMMIT}"
git -C "${CORE_DIR}" checkout FETCH_HEAD
git -C "${CORE_DIR}" reset --hard FETCH_HEAD
git -C "${CORE_DIR}" apply "${ABS_PATCH}"

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

echo "=== Building 64-bit (Cortex-A35, aarch64) ==="
make clean
RK3326_SDK="${SDK_DIR}/gcc-aarch64" make platform=rk3326 -j$(nproc)
mv vbam_libretro.so "${OUTPUT_DIR}/64/"

echo "=== Building 32-bit (Cortex-A7, NEON, armhf) ==="
make clean
RK3326_SDK="${SDK_DIR}/gcc-arm" make platform=rk3326-armhf -j$(nproc)
mv vbam_libretro.so "${OUTPUT_DIR}/32/"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/" "${OUTPUT_DIR}/32/"
