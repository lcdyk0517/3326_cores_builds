#!/bin/bash
set -e

# Standalone Dolphin (dolphin-emu-nogui, Vulkan over DRM/KMS), after
# christianhaitian/rk3566_core_builds scripts/dolphinsa.sh, on a 2026 upstream
# commit with the patches ported. Modern Dolphin needs C++20, which the emulator
# SDK's GCC 8.3/9.2 lacks, so this links against the Debian trixie arm64
# libraries (the dArkOS base) with the GCC 14 cross compiler instead of the SDK
# sysroot.
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_DIR="${ROOT_DIR}/dolphin"
OUTPUT_DIR="${ROOT_DIR}/output/opt/dolphinsa"
COMMIT="8d2ad1a662472955497e5bb79d7b9ec6999e1f0d"
TRIPLET=aarch64-linux-gnu
LIBDIR="/usr/lib/${TRIPLET}"

setup_glibc14_toolchain "${TRIPLET}"
if [ ! -f "${LIBDIR}/libevdev.so" ] || [ ! -f /usr/include/vulkan/vulkan.h ]; then
    echo "Error: missing arm64 development libraries. Enable the arm64 architecture and install:" >&2
    echo "  sudo dpkg --add-architecture arm64 && sudo apt update" >&2
    echo "  sudo apt install libasound2-dev:arm64 libudev-dev:arm64 libevdev-dev:arm64 \\" >&2
    echo "    libegl-dev:arm64 libgbm-dev:arm64 libdrm-dev:arm64 libvulkan-dev:arm64 libcurl4-openssl-dev:arm64 \\" >&2
    echo "    libpng-dev:arm64 zlib1g-dev:arm64 libbz2-dev:arm64 libzstd-dev:arm64" >&2
    exit 1
fi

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

# vk_mem_alloc.h needs these headers with GCC 14
sed -i 's~#include <cstdlib>~#include <cstdlib>\n#include <cstdint>\n#include <string>~' \
    Externals/VulkanMemoryAllocator/include/vk_mem_alloc.h

for patch_file in "${ROOT_DIR}"/patch/dolphinsa-patch-*.patch; do
    echo "Applying $(basename "${patch_file}")..."
    patch -Np1 < "${patch_file}"
done

cat > aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER "$(command -v "${TRIPLET}-gcc-14")")
set(CMAKE_CXX_COMPILER "$(command -v "${TRIPLET}-g++-14")")
set(CMAKE_AR "$(command -v "${TRIPLET}-gcc-ar-14")")
set(CMAKE_RANLIB "$(command -v "${TRIPLET}-gcc-ranlib-14")")
set(CMAKE_STRIP "$(command -v "${TRIPLET}-strip")")
set(CMAKE_LIBRARY_ARCHITECTURE ${TRIPLET})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)
TCEOF

export PKG_CONFIG_LIBDIR="${LIBDIR}/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig"
export PKG_CONFIG_PATH="${PKG_CONFIG_LIBDIR}"
export PKG_CONFIG_SYSROOT_DIR=""
# RK3326: 4x Cortex-A35 (armv8-a with CRC32; Dolphin's CMake adds the matching
# -march itself). -fno-plt saves an indirection on every libstdc++/libc call.
export CFLAGS="-O3 -mcpu=cortex-a35 -mtune=cortex-a35 -fno-plt"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="-Wl,-O1 -Wl,--as-needed -Wl,--gc-sections"

# LTO makes the final link slow and memory hungry; DOLPHIN_LTO=0 skips it.
# Bundled libraries only (USE_SYSTEM_LIBS=OFF), so the binary doesn't pick up
# whatever -dev packages the build host happens to have. Controllers are mapped
# through evdev, so SDL (a bundled SDL3 with a hotplug thread polling D-Bus) is
# left out.
rm -rf build
cmake -B build \
    -DCMAKE_TOOLCHAIN_FILE=aarch64-toolchain.cmake \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    $(command -v ccache >/dev/null && [ "${USE_CCACHE:-1}" != "0" ] && echo "-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache") \
    -DENABLE_HEADLESS=ON \
    -DENABLE_EGL=ON \
    -DENABLE_EVDEV=ON \
    -DLINUX_LOCAL_DEV=ON \
    -DENABLE_TESTS=OFF \
    -DENABLE_LLVM=OFF \
    -DENABLE_ANALYTICS=OFF \
    -DENABLE_X11=OFF \
    -DENABLE_LTO="$([ "${DOLPHIN_LTO:-1}" = "0" ] && echo OFF || echo ON)" \
    -DENABLE_VULKAN=ON \
    -DENABLE_QT=OFF \
    -DENABLE_NOGUI=ON \
    -DDISTRIBUTOR="dArkOS" \
    -DENABLE_ALSA=ON \
    -DENABLE_PULSEAUDIO=OFF \
    -DUSE_PULSE=OFF \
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

make -C build -j"$(nproc)"

mkdir -p "${OUTPUT_DIR}" "${OUTPUT_DIR}/lib"
"${TRIPLET}-strip" -o "${OUTPUT_DIR}/dolphin-emu-nogui" build/Binaries/dolphin-emu-nogui
# Bundle the C++ runtime: ArkOS (glibc 2.30 + GCC 9 libstdc++) cannot satisfy
# GLIBCXX_3.4.32. Harmless on dArkOS, required when running through the
# bundled glibc-2.42 runtime on ArkOS.
cp -L "${LIBDIR}/libstdc++.so.6" "${OUTPUT_DIR}/lib/"
cp -L "${LIBDIR}/libgcc_s.so.1" "${OUTPUT_DIR}/lib/"

# Default RK3326 configuration for the launcher to seed the user directory with
rm -rf "${OUTPUT_DIR}/defaults"
cp -a "${ROOT_DIR}/scripts/dolphinsa-defaults" "${OUTPUT_DIR}/defaults"

# LINUX_LOCAL_DEV builds look for the Sys data directory next to the binary
rm -rf "${OUTPUT_DIR}/Sys"
cp -a Data/Sys "${OUTPUT_DIR}/Sys"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/dolphin-emu-nogui"
