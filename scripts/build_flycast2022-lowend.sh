#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="flycast2022-lowend"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output"
PATCH_FILE="${ROOT_DIR}/patch/${CORE_NAME}.patch"
require_sdk
COMMIT="827b8b519d69b71684d31c123190976269fd7bc7"

# 克隆仓库（如果不存在）
if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 https://github.com/navy1978/${CORE_NAME}.git
fi

cd "${CORE_DIR}"

# 切换到指定 commit
git fetch --depth 1 origin "${COMMIT}"
git checkout FETCH_HEAD
git reset --hard FETCH_HEAD

# 彻底清理所有编译产物（包括被忽略的文件）
echo "Cleaning all build artifacts..."
git clean -fdx

# 应用补丁（如果有）
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    git apply "${PATCH_FILE}"
fi

mkdir -p "${OUTPUT_DIR}/64" "${OUTPUT_DIR}/32"

# 构建函数：参数1=架构(aarch64/arm)，参数2=platform值，参数3=输出子目录
build_flycast() {
    local arch=$1
    local platform=$2
    local output_sub=$3

    echo "=== Building ${output_sub}-bit (${arch}) with platform=${platform} ==="
    make clean

    # 删除可能残留的错误对象（尤其是 glsym）
    rm -f core/libretro-common/glsym/*.o

    # 设置交叉编译环境（SDK 提供）
    setup_sdk_environment "${arch}"

    # 通用构建参数
    # 关键问题：
    # 1. Makefile 用 LDFLAGS := 清空环境变量，所以必须通过 make 命令行传递 LDFLAGS
    # 2. SDK 的 environment-setup 对 arm 也硬编码了 aarch64 库路径，不可用
    # 3. librt.a 没有 -fPIC，不能用于 .so 链接，必须用 librt.so
    # 4. librt.so 符号链接指向绝对路径 /lib/... 在 sysroot 上下文中无法解析
    # 解决：用 -L 指向 sysroot 中的库目录 + -l:librt.so.1 强制使用共享库
    local EXTRA_LDFLAGS="${LDFLAGS}"
    local EXTRA_LIBS=""
    if [ "${arch}" = "arm" ]; then
        local SYSROOT="${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"
        EXTRA_LDFLAGS="${LDFLAGS} -fopenmp"
        EXTRA_LIBS="-l:librt.so.1 -lpthread -lm"
    fi

    make platform=${platform} \
         FORCE_GLES=1 \
         HAVE_LTCG=0 \
         AS="${CC}" \
         CC="${CC}" \
         CXX="${CXX}" \
         AR="${AR}" \
         ${EXTRA_LDFLAGS:+LDFLAGS="${EXTRA_LDFLAGS}"} \
         ${EXTRA_LIBS:+LIBS="${EXTRA_LIBS}"} \
         -j$(nproc)

    # 复制生成的 .so 文件
    cp flycast_libretro.so "${OUTPUT_DIR}/${output_sub}/flycast2022_libretro.so"
}

# 64位构建（AArch64，使用官方推荐的arm64平台）
build_flycast "aarch64" "arm64" "64"

# 32位构建（使用通用的armv平台，避免classic_armv8_a35的LTO/OpenMP问题）
build_flycast "arm" "armv" "32"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/64/" "${OUTPUT_DIR}/32/"