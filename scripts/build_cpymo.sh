#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/cpymo"
OUTPUT_DIR="${ROOT_DIR}/output/opt/pymo"
PATCH_FILE="${ROOT_DIR}/patch/cpymo.patch"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/Strrationalism/CPyMO.git cpymo
fi

cd "${CORE_DIR}"
git pull --ff-only 2>/dev/null || true

# Init submodules
git submodule update --init stb endianness.h 2>&1 | tail -3

# Apply patch
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    if git apply --check "${PATCH_FILE}" 2>/dev/null; then
        git apply "${PATCH_FILE}"
    elif git apply --reverse --check "${PATCH_FILE}" 2>/dev/null; then
        echo "Patch already applied."
    else
        echo "Error: CPyMO patch does not match this source checkout." >&2
        exit 1
    fi
fi

# Build
setup_sdk_environment aarch64
export CC="$(sdk_compiler aarch64-linux-gnu-gcc)"
export CFLAGS="--sysroot=${SYSROOT} -I${SYSROOT}/usr/include -I${SYSROOT}/usr/include/aarch64-linux-gnu -I${SYSROOT}/usr/include/SDL2 -DLIMIT_WINDOW_SIZE_TO_SCREEN -O3 -DNDEBUG -include stdlib.h -include string.h"
setup_sdk_link_flags "${SYSROOT}" aarch64-linux-gnu
export SDL2="${SYSROOT}/usr"

cd cpymo-backends/sdl2
make clean 2>/dev/null || true
make -f Makefile -f "${ROOT_DIR}/scripts/cpymo-build-flags.mk" \
    USE_SDL2_MIXER=1 SDK_CFLAGS="${CFLAGS}" SDK_LDFLAGS="${LDFLAGS}"

# Strip and copy
${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip cpymo
mkdir -p "${OUTPUT_DIR}"
cp cpymo "${OUTPUT_DIR}/cpymo"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/cpymo"
