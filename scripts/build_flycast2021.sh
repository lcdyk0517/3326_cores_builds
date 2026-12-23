#!/bin/bash
# Build flycast2021 libretro core: libretro/flycast at the 2021-era commit
# (45bd2f4) used by ArkOS-style distributions as "flycast2021".
#
# Builds:
#   - 64-bit (aarch64, GCC 8.3)  -> output/64/flycast2021_libretro.so
#       platform=unix ARCH=arm64 WITH_DYNAREC=arm64 (the standard buildbot
#       configuration; the 2021 Makefile has no plain "arm64" platform case)
#   - 32-bit (armhf,  GCC 8.3)  -> output/32/flycast2021_libretro.so
#       platform=classic_armv8_a35 (RK3326 tune, HAVE_OPENMP=0 built-in)
#
# Notes:
# - patch/flycast2021.patch: classic_armv8_a35's ASFLAGS lacks -c, so
#   CC_AS=gcc assembles AND links ngen_arm.S -> "undefined reference to
#   main". Same upstream bug as the flycast2022-lowend fork.
# - HAVE_VULKAN=0 for the 64-bit build: the SDK sysroot ships no Vulkan
#   headers and RK3326 targets are GLES anyway.
# - LDFLAGS is wiped by the Makefile (`LDFLAGS :=`), so the 32-bit build
#   gets its sysroot/-L paths on the command line. librt.a is non-PIC, so
#   -l:librt.so.1 forces the shared library.
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_NAME="flycast2021"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/flycast2021.patch"
COMMIT="45bd2f4e59708a7c16a5bb1cb90a94d1b39e330d"

# 克隆（如果不存在）
if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning libretro/flycast at ${COMMIT}..."
    cd "${ROOT_DIR}"
    git init "${CORE_NAME}"
    cd "${CORE_NAME}"
    git remote add origin https://github.com/libretro/flycast.git
fi

cd "${CORE_DIR}"

# 切换到指定 commit（并清理所有编译产物）
echo "Checking out ${COMMIT}..."
git fetch --depth 1 origin "${COMMIT}" 2>/dev/null || true
git checkout -f FETCH_HEAD
git reset --hard FETCH_HEAD
git clean -fdx

# 应用补丁（如果有）
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    git apply "${PATCH_FILE}"
fi

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

# 构建函数：参数1=架构(aarch64/arm)，参数2=输出子目录
build_flycast2021() {
    local arch=$1
    local output_sub=$2

    echo "=== Building flycast2021 ${output_sub}-bit (${arch}) ==="
    make clean 2>/dev/null || true
    rm -f core/libretro-common/glsym/*.o core/rec-ARM/ngen_arm.o core/rec-ARM64/*.o

    setup_sdk_environment "${arch}"

    local EXTRA_LDFLAGS="${LDFLAGS}"
    local EXTRA_LIBS=""
    local PLATFORM_ARGS=""
    if [ "${arch}" = "arm" ]; then
        local SYSROOT="${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"
        EXTRA_LDFLAGS="${LDFLAGS}"
        EXTRA_LIBS="-l:librt.so.1 -lpthread -lm"
        PLATFORM_ARGS="platform=classic_armv8_a35"
    else
        # 2021 Makefile has a dedicated arm64 case (unix + ARCH would clash
        # rec_cpp with rec_arm64: HAVE_GENERIC_JIT stays 1 in the unix block)
        PLATFORM_ARGS="platform=arm64 HAVE_VULKAN=0"
    fi

    make ${PLATFORM_ARGS} \
         FORCE_GLES=1 \
         HAVE_LTCG=0 \
         AS="${CC}" \
         CC="${CC}" \
         CXX="${CXX}" \
         AR="${AR}" \
         ${EXTRA_LDFLAGS:+LDFLAGS="${EXTRA_LDFLAGS}"} \
         ${EXTRA_LIBS:+LIBS="${EXTRA_LIBS}"} \
         -j$(nproc)

    cp flycast_libretro.so "${OUTPUT_DIR}/${output_sub}/flycast2021_libretro.so"
}

build_flycast2021 aarch64 64
build_flycast2021 arm 32

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/flycast2021_libretro.so" "${OUTPUT_DIR}/32/flycast2021_libretro.so"
