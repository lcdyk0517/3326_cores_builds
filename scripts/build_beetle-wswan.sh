#!/bin/bash
set -e

ROOT_DIR="$1"
CORE_NAME="beetle-wswan-libretro"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
COMMIT="4b01295838ea89e3f1355bbe4cb5cf98aa6108cd"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone https://github.com/libretro/${CORE_NAME}.git
fi

ABS_PATCH="$(cd "$(dirname "${PATCH_FILE}")" && pwd)/$(basename "${PATCH_FILE}")"

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}"
git checkout -f FETCH_HEAD
git reset --hard FETCH_HEAD
git clean -fd
git apply "${ABS_PATCH}"

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

build_wswan() {
    local arch=$1
    local output_sub=$2

    echo "=== Building ${output_sub}-bit (${arch}) ==="
    make clean

    source "${SDK_DIR}/environment-setup" "${arch}"
    make CC=${CC} CXX=${CXX} AR=${AR} -j$(nproc)

    local strip_bin="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip"
    [ "${arch}" = "arm" ] && strip_bin="${SDK_DIR}/gcc-arm/bin/arm-linux-gnueabihf-strip"
    ${strip_bin} mednafen_wswan_libretro.so

    mv mednafen_wswan_libretro.so "${OUTPUT_DIR}/${output_sub}/"
}

build_wswan "aarch64" "64"
build_wswan "arm" "32"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/mednafen_wswan_libretro.so" "${OUTPUT_DIR}/32/mednafen_wswan_libretro.so"
