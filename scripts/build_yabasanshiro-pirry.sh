#!/bin/bash
# Standalone Yaba Sanshiro (pirry edition) for RK3326 (aarch64, RK3326 SDK
# GCC 8.3). Source: pirrypirrypirry/yabasanshiro-pirry 1.6.5 with
# patch/yabasanshiro-pirry.patch (Chinese menu, 320p layout, ArkOS paths and
# cross-build fixes). Output: output/opt/yabasanshirosa/yabasanshiro-pirry,
# which install.sh places at opt/yabasanshiro/yabasanshiro-pirry.
set -e
# ExternalProject clones zlib from github.com/madler; ignore host git URL rewrites.
export GIT_CONFIG_GLOBAL=/dev/null

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/yabasanshiro-pirry"
OUTPUT_DIR="${ROOT_DIR}/output/opt/yabasanshirosa"
COMMIT="fab667e169c594429fa9a70887ea781e069e9ea2"
PATCH_FILE="${ROOT_DIR}/patch/yabasanshiro-pirry.patch"
HOST_TOOLS="${SDK_DIR}/host-tools"
JOBS="${JOBS:-$(nproc)}"

if [ ! -d "${CORE_DIR}/.git" ]; then
    echo "Cloning yabasanshiro-pirry..."
    git clone --filter=blob:none https://github.com/pirrypirrypirry/yabasanshiro-pirry.git "${CORE_DIR}"
fi

cd "${CORE_DIR}"
git reset --hard HEAD 2>/dev/null || true
git clean -fd 2>/dev/null || true
git fetch --depth 1 origin "${COMMIT}"
git checkout -f "${COMMIT}"
git submodule update --init --recursive --depth 1 2>/dev/null || true

echo "Applying $(basename "${PATCH_FILE}")..."
git apply "${PATCH_FILE}"

cp "${HOST_TOOLS}/bin2c" yabause/src/retro_arena/nanogui-sdl/bin2c
chmod +x yabause/src/retro_arena/nanogui-sdl/bin2c
cp "${HOST_TOOLS}/m68kmake" yabause/src/musashi/m68kmake
chmod +x yabause/src/musashi/m68kmake

rm -rf build
mkdir -p build/src/musashi
./yabause/src/musashi/m68kmake build/src/musashi yabause/src/musashi/m68k_in.c 2>/dev/null || true

setup_sdk_environment aarch64

export CFLAGS="${CFLAGS} -O3 -mcpu=cortex-a35 -mtune=cortex-a35 -fno-strict-aliasing -D_GNU_SOURCE -DEGL_NO_X11 -Wno-implicit-function-declaration -Wno-incompatible-pointer-types -Wno-int-conversion"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="${LDFLAGS} -Wl,-O1 -Wl,--hash-style=gnu -Wl,--allow-multiple-definition"

cd build
cmake ../yabause \
    -DYAB_PORTS=retro_arena \
    -DYAB_WANT_DYNAREC_DEVMIYAX=ON \
    -DYAB_WANT_ARM7=OFF \
    -DYAB_WANT_VULKAN=OFF \
    -DCMAKE_TOOLCHAIN_FILE="${SDK_DIR}/cmake-toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=Linux \
    -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DUSE_EGL=TRUE \
    -DGIT_EXECUTABLE=/usr/bin/git \
    -DPKG_CONFIG_EXECUTABLE="${PKG_CONFIG}"

make -j"${JOBS}"

mkdir -p "${OUTPUT_DIR}"
cp src/retro_arena/yabasanshiro "${OUTPUT_DIR}/yabasanshiro-pirry"
"${STRIP}" "${OUTPUT_DIR}/yabasanshiro-pirry"

echo "=== Done: yabasanshiro-pirry ==="
ls -lh "${OUTPUT_DIR}/yabasanshiro-pirry"
file "${OUTPUT_DIR}/yabasanshiro-pirry"
