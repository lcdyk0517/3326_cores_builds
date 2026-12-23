#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
setup_rust_aarch64
CORE_DIR="${ROOT_DIR}/ruffle-miyooflip"
OUTPUT_DIR="${ROOT_DIR}/output/opt/rufflesa"
PATCH_FILE="${ROOT_DIR}/patch/ruffle-arkos4clone.patch"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/aweigit/ruffle-miyooflip.git ruffle-miyooflip
fi

cd "${CORE_DIR}"
git pull --ff-only 2>/dev/null || true

# Apply patch
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    if git apply --check "${PATCH_FILE}" 2>/dev/null; then
        git apply "${PATCH_FILE}"
    elif ! git apply --reverse --check "${PATCH_FILE}" 2>/dev/null; then
        echo "Error: cannot apply Ruffle patch." >&2
        exit 1
    fi
fi

# Build
export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"
export PKG_CONFIG_PATH="${SYSROOT}/usr/lib/aarch64-linux-gnu/pkgconfig:${SYSROOT}/usr/lib/pkgconfig"


cargo build --release --target aarch64-unknown-linux-gnu -p sdl2test-u

# Strip and copy
${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip target/aarch64-unknown-linux-gnu/release/sdl2test-u
mkdir -p "${OUTPUT_DIR}"
cp target/aarch64-unknown-linux-gnu/release/sdl2test-u "${OUTPUT_DIR}/rufflesa"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/rufflesa"
