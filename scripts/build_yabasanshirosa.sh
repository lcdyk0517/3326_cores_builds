#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="yabause_backup"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output/opt/yabasanshirosa"
require_sdk

PATCH_PI4_FILE="${ROOT_DIR}/patch/yabasanshirosa-pi4.patch"
PATCH_PI4_1_9_0_FILE="${ROOT_DIR}/patch/yabasanshirosa-pi4-1-9-0.patch"
PATCH_PI4_2412_FILE="${ROOT_DIR}/patch/yabasanshirosa-pi4-2412.patch"

# Clone if not exists
if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 --branch pi4 https://github.com/lcdyk0517/${CORE_NAME}.git
fi

# Build function for a specific branch
build_branch() {
    local branch="$1"
    local patch_file="$2"
    local output_name="$3"
    local extra_cmake_args="$4"

    echo "=== Building branch: ${branch} -> ${output_name} ==="

    cd "${CORE_DIR}"

    # Clean and switch branch
    git reset --hard HEAD 2>/dev/null || true
    git clean -fd 2>/dev/null || true

    # Fetch the branch
    echo "Fetching branch: ${branch}"
    if ! git fetch --depth 1 origin "${branch}"; then
        echo "ERROR: Failed to fetch branch ${branch}"
        exit 1
    fi

    # Checkout branch (create if not exist)
    if git show-ref --verify --quiet refs/heads/"${branch}"; then
        # Branch exists locally, switch to it
        git checkout "${branch}"
        git reset --hard FETCH_HEAD
    else
        # Branch doesn't exist, create it from FETCH_HEAD
        git checkout -b "${branch}" FETCH_HEAD
    fi

    # Update submodules
    git submodule update --init --recursive 2>/dev/null || true

    # Apply patch
    if [ -f "${patch_file}" ]; then
        echo "Applying patch..."
        git apply "${patch_file}"
    fi

    local order_patch="${ROOT_DIR}/patch/yabasanshirosa-build-order.patch"
    if git apply --check "${order_patch}" 2>/dev/null; then
        git apply "${order_patch}"
    elif ! git apply --reverse --check "${order_patch}" 2>/dev/null; then
        echo "Error: YabaSanshiro build-order patch does not match ${branch}." >&2
        exit 1
    fi

    # Copy host tools
    cp "${SDK_DIR}/host-tools/bin2c" yabause/src/retro_arena/nanogui-sdl/bin2c
    chmod +x yabause/src/retro_arena/nanogui-sdl/bin2c

    cp "${SDK_DIR}/host-tools/m68kmake" yabause/src/musashi/m68kmake
    chmod +x yabause/src/musashi/m68kmake

    # Generate musashi sources
    mkdir -p build/src/musashi
    ./yabause/src/musashi/m68kmake build/src/musashi yabause/src/musashi/m68k_in.c 2>/dev/null || true

    # Load SDK environment
    setup_sdk_environment aarch64

    # Set flags
    # export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer" 下面的是和原生构建脚本一致添加-ftree-vectorize -funsafe-math-optimizations
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer -ftree-vectorize -funsafe-math-optimizations"
    export CXXFLAGS="${CFLAGS}"
    export LDFLAGS="${LDFLAGS} -Wl,-O1 -Wl,--hash-style=gnu -Wl,--allow-multiple-definition"

    # CMake and build
    mkdir -p build && cd build
    cmake ../yabause \
        -DYAB_PORTS=retro_arena \
        -DYAB_WANT_DYNAREC_DEVMIYAX=ON \
        -DYAB_WANT_ARM7=OFF \
        -DYAB_WANT_VULKAN=OFF \
        -DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DUSE_EGL=TRUE \
        ${extra_cmake_args} \
        -DBOOST_ROOT="${SDKTARGETSYSROOT}/usr" \
        -DBOOST_INCLUDEDIR="${SDKTARGETSYSROOT}/usr/include" \
        -DBOOST_LIBRARYDIR="${SDKTARGETSYSROOT}/usr/lib/aarch64-linux-gnu" \
        -DBoost_NO_SYSTEM_PATHS=ON -DBoost_NO_BOOST_CMAKE=ON \
        -DGIT_EXECUTABLE=/usr/bin/git \
        -DPKG_CONFIG_EXECUTABLE=${PKG_CONFIG}

    # Fix Json ExternalProject git issue
    if [ -d "src/retro_arena/Json/src/Json" ]; then
        cd src/retro_arena/Json/src/Json
        git init 2>/dev/null || true
        git add -A 2>/dev/null || true
        git commit -m "init" 2>/dev/null || true
        git tag -f v3.2.0 HEAD 2>/dev/null || true
        cd "${CORE_DIR}/build"
    fi

    make -j$(nproc)
    # make -j2

    # Copy output and strip
    mkdir -p "${OUTPUT_DIR}"
    cp src/retro_arena/yabasanshiro "${OUTPUT_DIR}/${output_name}"
    ${STRIP} "${OUTPUT_DIR}/${output_name}"

    echo "=== Done: ${output_name} ==="
    ls -lh "${OUTPUT_DIR}/${output_name}"
    file "${OUTPUT_DIR}/${output_name}"

    cd "${ROOT_DIR}"
}

# Build all three branches
build_branch "pi4" "${PATCH_PI4_FILE}" "yabasanshiro-pi4"
build_branch "pi4-1-9-0" "${PATCH_PI4_1_9_0_FILE}" "yabasanshiro"
build_branch "pi4-update-2412" "${PATCH_PI4_2412_FILE}" "yabasanshiro-2412"

echo "=== All builds complete ==="
ls -lh "${OUTPUT_DIR}/"