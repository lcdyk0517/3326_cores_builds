#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="parallel-n64"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
require_sdk

if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/libretro/${CORE_NAME}.git
fi

cd "${CORE_DIR}"

# Apply patches if any
for pf in "${ROOT_DIR}/patch/${CORE_NAME}"*.patch; do
    [ -f "$pf" ] && git apply --check "$pf" 2>/dev/null && git apply "$pf" || true
done

mkdir -p "${OUTPUT_DIR}/64"

echo "=== Building 64-bit (aarch64) ==="
find . -name "*.o" -delete

setup_sdk_environment aarch64

export CC="$(sdk_compiler aarch64-linux-gnu-gcc)"
export CXX="$(sdk_compiler aarch64-linux-gnu-g++)"
export AR="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-ar"
export STRIP="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip"
export SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

export CFLAGS="${CFLAGS} -O3 -fPIC"
export CXXFLAGS="${CFLAGS}"
# Preserve Makefile include/define/shared-library additions by exporting flags,
# rather than overriding CFLAGS/CXXFLAGS/LDFLAGS on the make command line.

make platform=unix \
    ARCH=aarch64 \
    WITH_DYNAREC=aarch64 \
    GLES=1 \
    GL_LIB="-lGLESv2" \
    FORCE_GLES=1 \
    HAVE_NEON=0 \
    HAVE_OPENGL=0 \
    CC="${CC}" CXX="${CXX}" AR="${AR}" \
    -j$(nproc)

mv parallel_n64_libretro.so "${OUTPUT_DIR}/64/"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/"
