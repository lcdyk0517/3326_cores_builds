#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="mame2010-libretro"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/mame2010.patch"
require_sdk
COMMIT="484456818393505dd4367e6e4c116c573c04a1ec"

if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/libretro/${CORE_NAME}.git
fi

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}" 2>/dev/null || true
git checkout "${COMMIT}" 2>/dev/null || true
git reset --hard HEAD
git clean -fd

if [ -f "${PATCH_FILE}" ]; then
    git apply "${PATCH_FILE}"
fi

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

build_mame() {
    local arch=$1
    local platform=$2
    local output_sub=$3
    echo "=== Building ${output_sub}-bit ==="
    make clean 2>/dev/null || true
    setup_sdk_environment "${arch}"
    # Upstream clears LDFLAGS; keep SDK search paths in compiler commands.
    export CC="${CC} ${LDFLAGS}" CXX="${CXX} ${LDFLAGS}"
    export AR
    make platform=${platform} -j$(nproc)
    mkdir -p "${OUTPUT_DIR}/${output_sub}"
    mv mame2010_libretro.so "${OUTPUT_DIR}/${output_sub}/mame2010_libretro.so"
}

build_mame "aarch64" "rk3326" "64"
build_mame "arm" "rk3326-armhf" "32"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/mame2010_libretro.so" "${OUTPUT_DIR}/32/mame2010_libretro.so"
