#!/bin/bash
set -e

ROOT_DIR="$1"
CORE_NAME="pcsx_rearmed_mod"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 https://github.com/lcdyk0517/${CORE_NAME}.git
fi

ABS_PATCH="$(cd "$(dirname "${PATCH_FILE}")" && pwd)/$(basename "${PATCH_FILE}")"

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}"
git checkout FETCH_HEAD
git reset --hard FETCH_HEAD
git apply "${ABS_PATCH}"
git submodule update --init --recursive

GPU_VARIANTS=("neon" "unai" "peops")

build_variant() {
    local arch=$1
    local platform=$2
    local gpu=$3
    local output_sub=$4

    local gpu_arg=""
    if [ "$gpu" != "neon" ]; then
        gpu_arg="BUILTIN_GPU=${gpu}"
    fi

    echo "=== Building ${arch} ${gpu} (platform=${platform}) ==="

    # 彻底清理
    make -f Makefile.libretro clean 2>/dev/null || true
    find . -name "*.o" -delete 2>/dev/null || true
    find . -name "*.a" -delete 2>/dev/null || true

    source "${SDK_DIR}/environment-setup" "${arch}"

    make -f Makefile.libretro platform=${platform} ${gpu_arg} -j$(nproc)

    mkdir -p "${OUTPUT_DIR}/${output_sub}"
    cp pcsx_rearmed_libretro.so "${OUTPUT_DIR}/${output_sub}/pcsx_rearmed_${gpu}_libretro.so"
    echo "Output: ${OUTPUT_DIR}/${output_sub}/pcsx_rearmed_${gpu}_libretro.so"
}

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

for gpu in "${GPU_VARIANTS[@]}"; do
    build_variant "aarch64" "rk3326" "$gpu" "64"
done

for gpu in "${GPU_VARIANTS[@]}"; do
    build_variant "arm" "classic_armv8_a35" "$gpu" "32"
done

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/"pcsx_rearmed_*.so
ls -lh "${OUTPUT_DIR}/32/"pcsx_rearmed_*.so