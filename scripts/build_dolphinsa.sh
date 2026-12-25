#!/bin/bash
set -e

# Standalone Dolphin (dolphin-emu-nogui, Vulkan over DRM/KMS), after
# christianhaitian/rk3566_core_builds scripts/dolphinsa.sh, on a 2026 upstream
# commit with the patches ported. Modern Dolphin needs C++20, which the emulator
# SDK's GCC 8.3/9.2 lacks, so this links against the Debian trixie arm64
# libraries (the dArkOS base) instead of the SDK sysroot.
# Built with clang, ThinLTO and a profile recorded on the console, which is
# faster than GCC 14 with LTO.
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_DIR="${ROOT_DIR}/dolphin"
OUTPUT_DIR="${ROOT_DIR}/output/opt/dolphinsa"
COMMIT="c3778d560a928eacb75afbe8db67cbdb7889ebd6"
TRIPLET=aarch64-linux-gnu
SYSROOT="${DOLPHIN_SYSROOT:-}"
LIBDIR="${SYSROOT:+${SYSROOT}}/usr/lib/${TRIPLET}"
INCLUDEDIR="${SYSROOT:+${SYSROOT}}/usr/include"
PROFILE="${ROOT_DIR}/patch/dolphinsa.profdata.xz"

# clang 21 gives slightly faster code than 19
CLANG=clang
CLANGXX=clang++
if command -v clang-21 >/dev/null && command -v clang++-21 >/dev/null && [ -x /usr/lib/llvm-21/bin/ld.lld ]; then
    CLANG=clang-21
    CLANGXX=clang++-21
fi
for tool in "${CLANG}" "${CLANGXX}" xz; do
    command -v "${tool}" >/dev/null || { echo "Error: ${tool} not found (clang 19 or later, lld and xz are required)" >&2; exit 1; }
done
LLVM_BIN="$(dirname "$("${CLANG}" -print-prog-name=ld.lld)")"
require_file "${LLVM_BIN}/ld.lld" "Install the lld package of the same version as clang."
require_file "${PROFILE}" "The Dolphin profile is required."
if [ ! -f "${LIBDIR}/libevdev.so" ] || [ ! -f "${INCLUDEDIR}/vulkan/vulkan.h" ]; then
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

# vk_mem_alloc.h needs these headers with the GCC 14 C++ library
sed -i 's~#include <cstdlib>~#include <cstdlib>\n#include <cstdint>\n#include <string>~' \
    Externals/VulkanMemoryAllocator/include/vk_mem_alloc.h

for patch_file in "${ROOT_DIR}"/patch/dolphinsa-patch-*.patch; do
    echo "Applying $(basename "${patch_file}")..."
    patch -Np1 < "${patch_file}"
done

xz -dc "${PROFILE}" > dolphinsa.profdata

cat > aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER "$(command -v "${CLANG}")")
set(CMAKE_CXX_COMPILER "$(command -v "${CLANGXX}")")
set(CMAKE_C_COMPILER_TARGET ${TRIPLET})
set(CMAKE_CXX_COMPILER_TARGET ${TRIPLET})
set(CMAKE_AR "${LLVM_BIN}/llvm-ar")
set(CMAKE_RANLIB "${LLVM_BIN}/llvm-ranlib")
set(CMAKE_STRIP "${LLVM_BIN}/llvm-strip")
set(CMAKE_LIBRARY_ARCHITECTURE ${TRIPLET})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(SYSROOT "${SYSROOT}")
if(NOT "\${SYSROOT}" STREQUAL "")
    set(CMAKE_SYSROOT "\${SYSROOT}")
    set(CMAKE_FIND_ROOT_PATH "\${SYSROOT}")
    set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
    set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
    set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
else()
    set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
    set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
    set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)
endif()
TCEOF

if [ -n "${SYSROOT}" ]; then
    GCC_DIR="$(ls -d "${SYSROOT}"/usr/lib/gcc/${TRIPLET}/* 2>/dev/null | head -1)"
    SYSROOT_FLAGS="--sysroot=${SYSROOT}"
    [ -n "${GCC_DIR}" ] && SYSROOT_FLAGS+=" --gcc-install-dir=${GCC_DIR}"
    export PKG_CONFIG_LIBDIR="${LIBDIR}/pkgconfig:${SYSROOT}/usr/share/pkgconfig"
    export PKG_CONFIG_PATH="${PKG_CONFIG_LIBDIR}"
    export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"
else
    SYSROOT_FLAGS=""
    export PKG_CONFIG_LIBDIR="${LIBDIR}/pkgconfig:/usr/lib/pkgconfig:/usr/share/pkgconfig"
    export PKG_CONFIG_PATH="${PKG_CONFIG_LIBDIR}"
    export PKG_CONFIG_SYSROOT_DIR=""
fi
# RK3326: 4x Cortex-A35 (armv8-a with CRC32; Dolphin's CMake adds the matching
# -march itself). -fno-plt saves an indirection on every libstdc++/libc call.
# LTO makes the final link slow and memory hungry; DOLPHIN_LTO=0 skips it.
LTO=""
[ "${DOLPHIN_LTO:-1}" = "0" ] || LTO="-flto=thin"
export CFLAGS="-mcpu=cortex-a35 -mno-outline-atomics -fomit-frame-pointer -fno-plt ${LTO} ${SYSROOT_FLAGS}"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="--ld-path=${LLVM_BIN}/ld.lld ${LTO} ${SYSROOT_FLAGS} -Wl,-O2 -Wl,--as-needed -Wl,--gc-sections -Wl,--icf=safe"
# The profile covers Dolphin's own sources only, not the bundled libraries.
PROFILE_FLAGS="-fprofile-instr-use=${PWD}/dolphinsa.profdata -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date -Wno-backend-plugin"

# Bundled libraries only (USE_SYSTEM_LIBS=OFF), so the binary doesn't pick up
# whatever -dev packages the build host happens to have.
rm -rf build
cmake -B build \
    -DCMAKE_TOOLCHAIN_FILE=aarch64-toolchain.cmake \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS_RELEASE="-O3 -DNDEBUG" \
    -DCMAKE_CXX_FLAGS_RELEASE="-O3 -DNDEBUG" \
    -DDOLPHIN_CXX_FLAGS="${PROFILE_FLAGS}" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    $(command -v ccache >/dev/null && [ "${USE_CCACHE:-1}" != "0" ] && echo "-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache") \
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
    -DENABLE_PULSEAUDIO=OFF \
    -DENABLE_CUBEB=OFF \
    -DUSE_UPNP=OFF \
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
"${LLVM_BIN}/llvm-strip" -o "${OUTPUT_DIR}/dolphin-emu-nogui" build/Binaries/dolphin-emu-nogui
# Bundle the C++ runtime: ArkOS (glibc 2.30 + GCC 9 libstdc++) cannot satisfy
# GLIBCXX_3.4.32. Harmless on dArkOS, required when running through the
# bundled glibc-2.42 runtime on ArkOS.
cp -L "${LIBDIR}/libstdc++.so.6" "${OUTPUT_DIR}/lib/"
cp -L "${LIBDIR}/libgcc_s.so.1" "${OUTPUT_DIR}/lib/"

# Default RK3326 configuration for the launcher to seed the user directory with
rm -rf "${OUTPUT_DIR}/defaults"
cp -a "${ROOT_DIR}/scripts/dolphinsa-defaults" "${OUTPUT_DIR}/defaults"

# Dolphin looks for the Sys data directory next to the running program, then in
# datadir. On ArkOS the running program is the bundled glibc loader, so only the
# datadir set above finds it there.
rm -rf "${OUTPUT_DIR}/Sys"
cp -a Data/Sys "${OUTPUT_DIR}/Sys"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/dolphin-emu-nogui"
