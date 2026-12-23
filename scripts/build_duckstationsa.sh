#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_DIR="${ROOT_DIR}/duckstation"
OUTPUT_DIR="${ROOT_DIR}/output/opt/duckstationsa"
require_sdk
setup_sdk_environment aarch64
PATCH_FILE="${ROOT_DIR}/patch/duckstationsa.patch"
COMMIT="5ab5070d73f1acc51e064bd96be4ba6ce3c06f5c"

if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git clone --recursive --depth 1 https://github.com/stenzek/duckstation.git
fi

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}" 2>/dev/null || true
git checkout "${COMMIT}" 2>/dev/null || true
git reset --hard HEAD
git clean -fd

ABS_PATCH="$(cd "$(dirname "${PATCH_FILE}")" && pwd)/$(basename "${PATCH_FILE}")"

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}"
git checkout FETCH_HEAD
git reset --hard FETCH_HEAD
git apply "${ABS_PATCH}"

# Write toolchain
cat > aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(SDK_DIR "\$ENV{SDK_DIR}")
set(SYSROOT "\${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc")
set(CMAKE_C_COMPILER "$(sdk_compiler aarch64-linux-gnu-gcc)")
set(CMAKE_CXX_COMPILER "$(sdk_compiler aarch64-linux-gnu-g++)")
set(CMAKE_ASM_COMPILER "$(sdk_compiler aarch64-linux-gnu-gcc)")
set(CMAKE_AR "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-ar")
set(CMAKE_RANLIB "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-ranlib")
set(CMAKE_STRIP "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip")
set(CMAKE_SYSROOT \${SYSROOT})
set(CMAKE_FIND_ROOT_PATH \${SYSROOT})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(PKG_CONFIG_EXECUTABLE "${PKG_CONFIG}")
set(CMAKE_EXE_LINKER_FLAGS "-B\${SYSROOT}/usr/lib/aarch64-linux-gnu/ -L\${SYSROOT}/usr/lib/aarch64-linux-gnu -L\${SYSROOT}/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
set(CMAKE_SHARED_LINKER_FLAGS "-B\${SYSROOT}/usr/lib/aarch64-linux-gnu/ -L\${SYSROOT}/usr/lib/aarch64-linux-gnu -L\${SYSROOT}/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
TCEOF

export SDK_DIR="${SDK_DIR}"
export CFLAGS="-O2 -march=armv8-a+crc -mtune=cortex-a35"
export CXXFLAGS="${CFLAGS}"

rm -rf build
cmake -B build \
    -DCMAKE_TOOLCHAIN_FILE=aarch64-toolchain.cmake \
    -DCMAKE_BUILD_TYPE=Release \
    -DANDROID=OFF \
    -DENABLE_DISCORD_PRESENCE=OFF \
    -DUSE_X11=OFF \
    -DBUILD_QT_FRONTEND=OFF \
    -DBUILD_NOGUI_FRONTEND=ON \
    -DBUILD_SHARED_LIBS=OFF \
    -DUSE_SDL2=ON \
    -DENABLE_CHEEVOS=ON \
    -DUSE_FBDEV=OFF \
    -DUSE_EVDEV=ON \
    -DUSE_EGL=ON \
    -DUSE_DRMKMS=ON \
    -DUSE_MALI=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5

make -C build -j$(nproc)

# Fix sysroot paths in binary
SYSROOT_LIB="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr/lib/aarch64-linux-gnu"
python3 -c "
import sys
with open('build/bin/duckstation-nogui', 'rb') as f:
    data = f.read()
for lib in ['libgbm.so', 'libEGL.so']:
    old_path = b'${SYSROOT_LIB}/' + lib.encode()
    new_name = lib.replace('.so', '.so.1').encode() + b'\x00'
    new_path = new_name + b'\x00' * (len(old_path) - len(new_name))
    data = data.replace(old_path, new_path)
with open('build/bin/duckstation-nogui', 'wb') as f:
    f.write(data)
"

mkdir -p "${OUTPUT_DIR}"
${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip build/bin/duckstation-nogui
cp build/bin/duckstation-nogui "${OUTPUT_DIR}/duckstation-nogui"

# patch/duckstationsa.patch pins DuckStation's program directory to
# /home/ark/.config/duckstation, so its package data (fonts, game database,
# shaders, input profiles) must be installed there. Without it the emulator
# cannot load its font and crashes right after the GPU context is created.
DATA_DIR="${ROOT_DIR}/output/duckstation-data"
rm -rf "${DATA_DIR}"
mkdir -p "${DATA_DIR}"
cp -a "${CORE_DIR}/data/." "${DATA_DIR}/"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/duckstation-nogui"
ls "${DATA_DIR}"
