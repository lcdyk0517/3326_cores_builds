#!/bin/bash
# Build DSperate (standalone NDS emulator, https://github.com/beebono/DSperate)
# for RK3326 with the rk3326-sdk-proper toolchain.
#
# Builds:
#   - 64-bit (aarch64, GCC 8.3)  -> dsperate-64/
#   - 32-bit (armhf,  GCC 8.3)  -> dsperate-32/
#
# Notes vs. the on-device ArkOS script:
# - DSPERATE_PGO=OFF: PGO modes inject -fprofile-prefix-path (GCC 9+ only) and
#   the committed profiles are from GCC 13.3, which old GCC cannot consume.
# - GCC 9.2 in this SDK is NOT usable: its libstdc++fs.a only contains
#   std::experimental::filesystem (final std::filesystem symbols removed), so
#   anything needing std::filesystem cannot link. Use the default GCC 8.3.
# - ARM32: the SDK's environment-setup hardcodes aarch64 -L paths and
#   aarch64-only pkg-config dirs; LDFLAGS/PKG_CONFIG are overridden below.
#
# Source changes are tracked in patch/dsperate-gcc-compat.patch (CMakeLists:
# link Threads::Threads for glibc < 2.34, and libstdc++fs for GCC < 10).
#
# SDK modification (one-time, done by fix_arm_sdk_sdl2 below, originals kept
# as *.bak-2.0.9): the arm sysroot's SDL2 (2.0.9, no KMSDRM syswm enum, no
# SDL_TouchFingerEvent::windowID) is too old for the frontend. Replaced with
# the device's SDL2 2.0.20 (arkos4clone "norotate" build) and the aarch64
# sysroot's patched SDL2 headers.
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
SRC_DIR="${ROOT_DIR}/DSperate"
ARKOS_DIR="${ARKOS_DIR:-${ROOT_DIR}/../arkos4clone}"
SDL2_32="${SDL2_32:-${ARKOS_DIR}/rootfs/ArkOS/home/ark/.quirks/rotate/sdl2/32/libSDL2-2.0.so.0.3200.10.norotate}"
SDL2_32="$(realpath -m -- "${SDL2_32}")"

# CMake may drop /usr/include as implicit, although the cross compiler searches
# its sysroot there. Stage only architecture-independent Vulkan headers.
if [ -z "${VULKAN_HEADERS_DIR:-}" ]; then
    VULKAN_HEADERS_DIR="${ROOT_DIR}/build-deps/vulkan-headers/include"
    require_file /usr/include/vulkan/vulkan.h "Install libvulkan-dev, or set VULKAN_HEADERS_DIR to a Vulkan-Headers include directory."
    mkdir -p "${VULKAN_HEADERS_DIR}"
    cp -a /usr/include/vulkan "${VULKAN_HEADERS_DIR}/"
    if [ -d /usr/include/vk_video ]; then
        cp -a /usr/include/vk_video "${VULKAN_HEADERS_DIR}/"
    fi
fi
VULKAN_HEADERS_DIR="$(realpath -m -- "${VULKAN_HEADERS_DIR}")"
require_file "${VULKAN_HEADERS_DIR}/vulkan/vulkan.h" "Set VULKAN_HEADERS_DIR to a Vulkan-Headers include directory."

cd "${ROOT_DIR}"

if [ ! -d "${SRC_DIR}" ]; then
    echo "Cloning DSperate (depth 1)..."
    git clone --depth 1 https://github.com/beebono/DSperate.git
fi

cd "${SRC_DIR}"
if ! grep -q "link_libraries(Threads::Threads)" CMakeLists.txt; then
    echo "Applying patch/dsperate-gcc-compat.patch..."
    git apply "${ROOT_DIR}/patch/dsperate-gcc-compat.patch"
fi

if ! grep -q 'option(DSPERATE_LTO' CMakeLists.txt; then
    git apply "${ROOT_DIR}/patch/dsperate-sdk-lto.patch"
fi

# --- one-time arm sysroot SDL2 replacement ---------------------------------
fix_arm_sdk_sdl2() {
    local ALIB="${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"
    local AINC="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr/include/SDL2"
    local ULIB="${ALIB}/usr/lib/arm-linux-gnueabihf"
    if [ -e "${ULIB}/libSDL2.so" ] && [ ! -e "${ULIB}/libSDL2.so.bak-2.0.9" ]; then
        require_file "${SDL2_32}" "Set SDL2_32 to the 32-bit norotate SDL2 library (or ARKOS_DIR to an arkos4clone checkout)."
        echo "Replacing arm sysroot SDL2 with device 2.0.20 (originals -> *.bak-2.0.9)..."
        mv "${ALIB}/usr/include/SDL2" "${ALIB}/usr/include/SDL2.bak-2.0.9"
        cp -a "${AINC}" "${ALIB}/usr/include/SDL2"
        for d in "${ULIB}" "${ALIB}/lib/arm-linux-gnueabihf"; do
            for f in libSDL2.so libSDL2-2.0.so.0 libSDL2-2.0.so.0.9.0; do
                [ -e "$d/$f" ] && mv "$d/$f" "$d/$f.bak-2.0.9"
            done
        done
        cp "${SDL2_32}" "${ULIB}/libSDL2-2.0.so.0.3200.10.norotate"
        ( cd "${ULIB}" && ln -sf libSDL2-2.0.so.0.3200.10.norotate libSDL2-2.0.so.0 \
                             && ln -sf libSDL2-2.0.so.0 libSDL2.so )
    fi
}

fix_arm_sdk_sdl2

build_one() {
    local arch="$1" builddir="$2" out="$3" stripbin="$4"
    # 编译器/架构变了必须清 build 目录
    rm -rf "build/${builddir}"
    setup_sdk_environment "${arch}"
    # arm 环境的 LDFLAGS 硬编码了 aarch64 库路径，这里按架构重写
    local libdir="aarch64-linux-gnu"
    [ "${arch}" = "arm" ] && libdir="arm-linux-gnueabihf"
    export LDFLAGS="--sysroot=${SDKTARGETSYSROOT} -L${SDKTARGETSYSROOT}/usr/lib/${libdir} -L${SDKTARGETSYSROOT}/lib/${libdir}"
    # SDK GCC 8 armhf crashes internally during LTO; keep it for aarch64.
    local lto=ON
    if [ "${arch}" = "arm" ]; then
        lto=OFF
    fi
    cmake -S . -B "build/${builddir}" -G "Unix Makefiles" \
        -DCMAKE_TOOLCHAIN_FILE="${SDK_DIR}/cmake-toolchain.cmake" \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo \
        -DDSPERATE_LTO="${lto}" \
        -DDSPERATE_VULKAN_INCLUDE="${VULKAN_HEADERS_DIR}" \
        -DDSPERATE_TESTS=OFF \
        -DDSPERATE_HEADLESS=OFF \
        -DDSPERATE_WAYLAND=OFF \
        -DDSPERATE_PGO=OFF
    cmake --build "build/${builddir}" -j"$(nproc)"
    mkdir -p "${ROOT_DIR}/${out}"
    "${stripbin}" "build/${builddir}/src/frontend/sdl/dsperate"
    cp "build/${builddir}/src/frontend/sdl/dsperate" "${ROOT_DIR}/${out}/."
    echo "Done: ${out}/dsperate"
}

build_one aarch64 host   dsperate-64 "${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip"
build_one arm     arm32  dsperate-32 "${SDK_DIR}/gcc-arm/bin/arm-linux-gnueabihf-strip"
