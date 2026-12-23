#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="chimerasnes"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
require_sdk
COMMIT="04c57c2902c25f36ae5a5d9c57aff851a772c868"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 https://github.com/jamsilva/${CORE_NAME}.git
fi

ABS_PATCH="$(cd "$(dirname "${PATCH_FILE}")" && pwd)/$(basename "${PATCH_FILE}")"

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}"
git checkout FETCH_HEAD
git reset --hard FETCH_HEAD
git apply "${ABS_PATCH}"

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

build_chimerasnes() {
    local arch=$1
    local platform=$2
    local output_sub=$3

    echo "=== Building ${output_sub}-bit (${arch}) ==="
    make clean

    setup_sdk_environment "${arch}"
    # Select real startup objects and libraries for this architecture. The SDK
    # can contain stale crt*.o symlinks and exports aarch64 -L paths for arm.
    local libdir="${SDKTARGETSYSROOT}/usr/lib/${HOST}"
    require_file "${libdir}/crti.o" "The SDK must contain ${HOST} C runtime startup objects."
    export LDFLAGS="--sysroot=${SDKTARGETSYSROOT} -B${libdir}/ -L${libdir} -L${SDKTARGETSYSROOT}/usr/lib -L${SDKTARGETSYSROOT}/lib/${HOST} -lstdc++"
    make platform=${platform} -j$(nproc)

    mv chimerasnes_libretro.so "${OUTPUT_DIR}/${output_sub}/"
}

build_chimerasnes "aarch64" "rk3326" "64"
build_chimerasnes "arm" "rk3326-armhf" "32"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/" "${OUTPUT_DIR}/32/"