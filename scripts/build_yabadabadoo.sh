#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="yabadabadoo"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output/32"
PATCH_DIR="${ROOT_DIR}/patch"
require_sdk

# Clone if needed (full clone: patches are pinned to the moving HEAD)
if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --recursive https://github.com/ProRapSuperstarOriginalMaster/${CORE_NAME}.git
fi

cd "${CORE_DIR}"
git reset --hard HEAD 2>/dev/null || true
git clean -fd 2>/dev/null || true
git submodule update --init --recursive 2>&1 | tail -1

# Apply patches (001 regenerated against HEAD; 002/003 from the original set)
for patch_file in "${PATCH_DIR}"/yabadabadoo-patch-*.patch; do
    if [ -f "${patch_file}" ]; then
        echo "Applying $(basename "${patch_file}")..."
        git apply "${patch_file}"
    fi
done

mkdir -p "${OUTPUT_DIR}"

# 32-bit ARMHF core: ARM dynamic recompiler (DYNAREC=3), Cortex-A35 tuned
echo "=== Building yabadabadoo libretro core (armhf) ==="
make -C yabause/src/libretro clean 2>/dev/null || true

setup_sdk_environment arm
make -C yabause/src/libretro platform=rk3326_armhf -j$(nproc)

STRIP_BIN="${SDK_DIR}/gcc-arm/bin/arm-linux-gnueabihf-strip"
${STRIP_BIN} yabause/src/libretro/yabadabadoo_libretro.so

cp yabause/src/libretro/yabadabadoo_libretro.so "${OUTPUT_DIR}/"

gitcommit=$(git log | grep -m 1 commit | cut -c -14 | cut -c 8-)
echo "${gitcommit}" > "${OUTPUT_DIR}/yabadabadoo_libretro.so.commit"

echo "=== Done: yabadabadoo_libretro.so (commit ${gitcommit}) ==="
ls -lh "${OUTPUT_DIR}/yabadabadoo_libretro.so"*
file "${OUTPUT_DIR}/yabadabadoo_libretro.so"
