#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
COMP_DIR="${ROOT_DIR}/fake-08sa"
OUTPUT_DIR="${ROOT_DIR}/output/opt/fake08"
PATCH_DIR="${ROOT_DIR}/patch"

if [ ! -d "${COMP_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --recursive https://github.com/jtothebell/fake-08.git fake-08sa
fi

cd "${COMP_DIR}"

for pf in "${PATCH_DIR}"/fake08sa*.patch; do
    [ -f "$pf" ] && git apply --check "$pf" 2>/dev/null && git apply "$pf" || true
done

setup_sdk_environment aarch64

export SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
export CC="$(sdk_compiler aarch64-linux-gnu-gcc)"
export CXX="$(sdk_compiler aarch64-linux-gnu-g++)"
export CFLAGS="-std=c++17 -march=armv8-a -mtune=cortex-a35 -O3 -fPIC -I${SYSROOT}/usr/include"
export CXXFLAGS="-std=c++17 -march=armv8-a -mtune=cortex-a35 -O3 -fPIC -I${SYSROOT}/usr/include"
export LDFLAGS="-L${SYSROOT}/usr/lib/aarch64-linux-gnu"

# The recursive SDL Makefile resets all flag variables; compiler arguments
# survive those resets and also reach the final link command.
export CXX="${CXX} --sysroot=${SYSROOT} -B${SYSROOT}/usr/lib/aarch64-linux-gnu/ -march=armv8-a -mtune=cortex-a35 -O3"

make clean-sdl2 || true
make sdl2 -j$(nproc)

${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip platform/SDL2Desktop/FAKE08

mkdir -p "${OUTPUT_DIR}"
cp platform/SDL2Desktop/FAKE08 "${OUTPUT_DIR}/fake08"

echo "=== fake08 done ==="
ls -lh "${OUTPUT_DIR}/fake08"
