#!/bin/bash
set -e

ROOT_DIR="$1"
CORE_NAME="snes9x2010"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
SDK_DIR="${ROOT_DIR}/rk3326-sdk"
COMMIT="da064275845dfa57e14eb0e5b5c7ddcc117e9f06"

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

echo "=== Building 64-bit (Cortex-A35, aarch64) ==="
make -f Makefile.libretro clean
RK3326_SDK="${SDK_DIR}/gcc-aarch64" make -f Makefile.libretro platform=rk3326 -j$(nproc)
mv snes9x2010_libretro.so "${OUTPUT_DIR}/64/"

echo "=== Building 32-bit (Cortex-A7, NEON, armhf) ==="
make -f Makefile.libretro clean
RK3326_SDK="${SDK_DIR}/gcc-arm" make -f Makefile.libretro platform=rk3326-armhf -j$(nproc)
mv snes9x2010_libretro.so "${OUTPUT_DIR}/32/"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/" "${OUTPUT_DIR}/32/"
