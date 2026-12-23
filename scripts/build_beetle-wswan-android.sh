#!/bin/bash
set -e

ROOT_DIR="$1"
CORE_NAME="beetle-wswan-libretro"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output/android"

# The core Makefile has no android platform branch (it would fall into the
# Windows branch), so build with platform=unix and drive it with NDK clang.
NDK_DIR="${ANDROID_NDK:-/home/lcdyk/android-ndk-r27c}"
NDK_TOOLCHAIN="${NDK_DIR}/toolchains/llvm/prebuilt/linux-x86_64/bin"
API=21

if [ ! -x "${NDK_TOOLCHAIN}/llvm-ar" ]; then
    echo "NDK toolchain not found at ${NDK_TOOLCHAIN}" >&2
    echo "Set ANDROID_NDK or install the NDK to ${NDK_DIR}" >&2
    exit 1
fi

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone https://github.com/libretro/${CORE_NAME}.git
fi

mkdir -p "${OUTPUT_DIR}/arm64-v8a" "${OUTPUT_DIR}/armeabi-v7a"

build_android() {
    local cc_prefix=$1
    local abi=$2

    echo "=== Building Android ${abi} ==="
    cd "${CORE_DIR}"
    make clean

    make platform=unix \
        CC="${NDK_TOOLCHAIN}/${cc_prefix}-clang" \
        CXX="${NDK_TOOLCHAIN}/${cc_prefix}-clang++" \
        AR="${NDK_TOOLCHAIN}/llvm-ar" \
        -j"$(nproc)"

    "${NDK_TOOLCHAIN}/llvm-strip" mednafen_wswan_libretro.so
    mv mednafen_wswan_libretro.so "${OUTPUT_DIR}/${abi}/"
}

build_android "aarch64-linux-android${API}" "arm64-v8a"
build_android "armv7a-linux-androideabi${API}" "armeabi-v7a"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/arm64-v8a/mednafen_wswan_libretro.so" \
       "${OUTPUT_DIR}/armeabi-v7a/mednafen_wswan_libretro.so"
