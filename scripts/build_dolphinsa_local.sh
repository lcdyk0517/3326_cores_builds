#!/bin/bash
# Local variant of scripts/build_dolphinsa.sh using the Debian trixie arm64
# sysroot at ~/sdl2_xbuild/sysroot plus the GCC 14 cross compiler.
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh"
CORE_DIR="${ROOT_DIR}/dolphin"
OUTPUT_DIR="${ROOT_DIR}/output/opt/dolphinsa"
COMMIT="c3778d560a928eacb75afbe8db67cbdb7889ebd6"
SYSROOT="$HOME/sdl2_xbuild/sysroot"
LIBDIR="${SYSROOT}/usr/lib/aarch64-linux-gnu"
CROSS="$HOME/libretro/cross-gcc14/usr/bin"
TRIPLET=aarch64-linux-gnu

export PATH="${CROSS}:${PATH}"
if [ ! -x "${CROSS}/${TRIPLET}-gcc-14" ]; then
    echo "missing ${CROSS}/${TRIPLET}-gcc-14" >&2
    exit 1
fi
for f in libevdev.so libasound.so libudev.so libgbm.so libdrm.so libvulkan.so; do
    [ -f "${LIBDIR}/${f}" ] || { echo "missing ${LIBDIR}/${f}" >&2; exit 1; }
done

if [ ! -d "${CORE_DIR}/.git" ]; then
    mkdir -p "${CORE_DIR}"
    git -C "${CORE_DIR}" init -q
    git -C "${CORE_DIR}" remote add origin https://github.com/dolphin-emu/dolphin.git
fi
cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}"
git checkout -q -f "${COMMIT}"
git clean -fdxq -e build
git submodule update --init --recursive --depth 1

sed -i 's~#include <cstdlib>~#include <cstdlib>\n#include <cstdint>\n#include <string>~' \
    Externals/VulkanMemoryAllocator/include/vk_mem_alloc.h

for patch_file in "${ROOT_DIR}"/patch/dolphinsa-patch-*.patch; do
    echo "Applying $(basename "${patch_file}")..."
    patch -Np1 < "${patch_file}"
done

cat > aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER "${CROSS}/${TRIPLET}-gcc-14")
set(CMAKE_CXX_COMPILER "${CROSS}/${TRIPLET}-g++-14")
set(CMAKE_AR "${CROSS}/${TRIPLET}-gcc-ar-14")
set(CMAKE_RANLIB "${CROSS}/${TRIPLET}-gcc-ranlib-14")
set(CMAKE_STRIP "${CROSS}/${TRIPLET}-strip")
set(CMAKE_SYSROOT "${SYSROOT}")
set(CMAKE_FIND_ROOT_PATH "${SYSROOT}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
TCEOF
# root path mode "BOTH" like the upstream recipe: host /usr may carry generated tools
sed -i 's/CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY/CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH/; s/CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY/CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH/; s/CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY/CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH/' aarch64-toolchain.cmake

export PKG_CONFIG_LIBDIR="${LIBDIR}/pkgconfig:${SYSROOT}/usr/share/pkgconfig"
export PKG_CONFIG_PATH="${PKG_CONFIG_LIBDIR}"
export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"
export CFLAGS="-O3 -mcpu=cortex-a35 -mtune=cortex-a35 -fno-plt"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="-Wl,-O1 -Wl,--as-needed -Wl,--gc-sections"

rm -rf build
cmake -B build \
    -DCMAKE_TOOLCHAIN_FILE=aarch64-toolchain.cmake \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DENABLE_HEADLESS=ON \
    -DENABLE_EGL=ON \
    -DENABLE_EVDEV=ON \
    -Ddatadir=/opt/dolphin \
    -DENABLE_TESTS=OFF \
    -DENABLE_LLVM=OFF \
    -DENABLE_ANALYTICS=OFF \
    -DENABLE_X11=OFF \
    -DENABLE_LTO=OFF \
    -DENABLE_VULKAN=ON \
    -DENABLE_QT=OFF \
    -DENABLE_NOGUI=ON \
    -DDISTRIBUTOR="dArkOS" \
    -DENABLE_ALSA=ON \
    -DENABLE_CUBEB=OFF \
    -DENABLE_CLI_TOOL=OFF \
    -DENABLE_AUTOUPDATE=OFF \
    -DUSE_RETRO_ACHIEVEMENTS=OFF \
    -DUSE_DISCORD_PRESENCE=OFF \
    -DENABLE_DRM=ON \
    -DUSE_MGBA=OFF \
    -DENABLE_SDL=ON \
    -DUSE_SYSTEM_LIBS=OFF \
    -DENABLE_WAYLAND=OFF \
    -DENCODE_FRAMEDUMPS=OFF

make -C build -j8

mkdir -p "${OUTPUT_DIR}"
"${CROSS}/${TRIPLET}-strip" -o "${OUTPUT_DIR}/dolphin-emu-nogui" build/Binaries/dolphin-emu-nogui
rm -rf "${OUTPUT_DIR}/defaults"
cp -a "${ROOT_DIR}/scripts/dolphinsa-defaults" "${OUTPUT_DIR}/defaults"
rm -rf "${OUTPUT_DIR}/Sys"
cp -a Data/Sys "${OUTPUT_DIR}/Sys"
echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/dolphin-emu-nogui"
