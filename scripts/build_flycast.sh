#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/flycast"
OUTPUT_DIR="${ROOT_DIR}/output/opt/flycastsa"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

# Clone if needed
if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone https://github.com/flyinghead/flycast.git
fi

build_version() {
    local tag="$1"
    local compiler="$2"        # gcc8, gcc9 or clang
    local out_suffix="$3"      # appended to the binary name ("" for the standard build)
    local extra_cmake="$4"     # extra cmake args; carries -DUSE_VULKAN=ON
    shift 4

    if [ "$compiler" = "clang" ]; then
        for tool in clang clang++ xz; do
            command -v "${tool}" >/dev/null || { echo "Error: ${tool} not found (clang 19 or later, lld and xz are required)" >&2; exit 1; }
        done
        LLVM_BIN="$(dirname "$(clang -print-prog-name=ld.lld)")"
        require_file "${LLVM_BIN}/ld.lld" "Install the lld package of the same version as clang."
        require_file "${ROOT_DIR}/patch/flycast-${tag}.profdata.xz" "The Flycast profile is required."
    fi

    echo "=== Building flycast ${tag} (${compiler}) ==="
    cd "${CORE_DIR}"
    git reset --hard HEAD 2>/dev/null || true
    git clean -fd 2>/dev/null || true
    git -c url.https://github.com/.insteadof=git@github.com: fetch --depth 1 origin tag "${tag}" 2>/dev/null || \
        git -c url.https://github.com/.insteadof=git@github.com: fetch --depth 1 origin "${tag}"
    git checkout -f "${tag}" 2>&1 | tail -1
    git -c url.https://github.com/.insteadof=git@github.com: submodule update --init --recursive 2>&1 | tail -3

    # SoundTouch for the ALSA time-stretch backend (consumed by flycast-v2.7-soundtouch.patch)
    if [ ! -d "${CORE_DIR}/core/deps/soundtouch" ]; then
        git clone -q https://github.com/stenzek/soundtouch.git "${CORE_DIR}/core/deps/soundtouch" && \
            git -C "${CORE_DIR}/core/deps/soundtouch" checkout -q b281fda49645c158c2085e1f2e0c3b82c84379ac
    fi

    # glslang's submodule clone aborts intermittently; repair it for Vulkan builds
    if [[ "${extra_cmake}" == *USE_VULKAN=ON* ]] && [ ! -f "${CORE_DIR}/core/deps/glslang/CMakeLists.txt" ]; then
        echo "Repairing glslang submodule..."
        rm -rf "${CORE_DIR}/core/deps/glslang"
        git clone -q https://github.com/KhronosGroup/glslang.git "${CORE_DIR}/core/deps/glslang"
        git -C "${CORE_DIR}/core/deps/glslang" checkout -q "$(git -C ${CORE_DIR} ls-tree HEAD core/deps/glslang | awk '{print $3}')"
    fi

    for patch_file in "$@"; do
        if [ -f "${patch_file}" ]; then
            echo "Applying patch ${patch_file}..."
            git apply "${patch_file}"
        fi
    done

    TG_FS="${CORE_DIR}/core/deps/tinygettext/src/unix_file_system.cpp"
    if [ -f "${TG_FS}" ] && grep -q "std::filesystem" "${TG_FS}"; then
        echo "Applying tinygettext std::filesystem fix..."
        git -C "${CORE_DIR}/core/deps/tinygettext" apply "${ROOT_DIR}/patch/tinygettext-posix-fs.patch"
    fi

    ZH_PO="${CORE_DIR}/resources/i18n/zh_CN.po"
    if [ -f "${ZH_PO}" ] && [ -f "${ROOT_DIR}/patch/flycast-v2.7-zh_CN.po" ]; then
        echo "Installing Chinese translation..."
        cp "${ROOT_DIR}/patch/flycast-v2.7-zh_CN.po" "${ZH_PO}"
    fi

    if [ "$compiler" != "gcc8" ]; then
        setup_sdk_environment aarch64 gcc9
    else
        setup_sdk_environment aarch64
    fi

    # Write toolchain
    if [ "$compiler" = "clang" ]; then
        # The C++ library of the SDK's GCC 8.3, clang's own linker
        cat > ${CORE_DIR}/aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(SYSROOT "${SYSROOT}")
set(CMAKE_C_COMPILER "$(command -v clang)")
set(CMAKE_CXX_COMPILER "$(command -v clang++)")
set(CMAKE_ASM_COMPILER "$(command -v clang)")
set(CMAKE_C_COMPILER_TARGET aarch64-linux-gnu)
set(CMAKE_CXX_COMPILER_TARGET aarch64-linux-gnu)
set(CMAKE_ASM_COMPILER_TARGET aarch64-linux-gnu)
set(GCC_INSTALL "--gcc-install-dir=${SDK_DIR}/gcc-aarch64/lib/gcc/aarch64-linux-gnu/8.3.0")
set(CMAKE_C_FLAGS_INIT "\${GCC_INSTALL} --sysroot=\${SYSROOT}")
set(CMAKE_CXX_FLAGS_INIT "\${GCC_INSTALL} --sysroot=\${SYSROOT}")
set(CMAKE_ASM_FLAGS_INIT "\${GCC_INSTALL} --sysroot=\${SYSROOT}")
set(CMAKE_AR "${LLVM_BIN}/llvm-ar")
set(CMAKE_RANLIB "${LLVM_BIN}/llvm-ranlib")
set(CMAKE_STRIP "${LLVM_BIN}/llvm-strip")
set(CMAKE_SYSROOT \${SYSROOT})
set(CMAKE_FIND_ROOT_PATH \${SYSROOT})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(PKG_CONFIG_EXECUTABLE "${PKG_CONFIG}")
set(CMAKE_EXE_LINKER_FLAGS "--ld-path=${LLVM_BIN}/ld.lld -Wl,--gc-sections -L\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
set(CMAKE_SHARED_LINKER_FLAGS "\${CMAKE_EXE_LINKER_FLAGS}")
set(CMAKE_CXX_STANDARD_LIBRARIES "-lstdc++fs")
TCEOF
    elif [ "$compiler" = "gcc9" ]; then
        cat > ${CORE_DIR}/aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
# Absolute SDK_DIR: re-running cmake without the SDK env must not break the sysroot
set(SDK_DIR "${SDK_DIR}")
set(SYSROOT "${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc")
set(GCC_DIR "${SDK_DIR}/gcc-aarch64-9.2")
set(CMAKE_C_COMPILER "\${GCC_DIR}/bin/aarch64-none-linux-gnu-gcc")
set(CMAKE_CXX_COMPILER "\${GCC_DIR}/bin/aarch64-none-linux-gnu-g++")
set(CMAKE_ASM_COMPILER "\${GCC_DIR}/bin/aarch64-none-linux-gnu-gcc")
set(CMAKE_AR "\${GCC_DIR}/bin/aarch64-none-linux-gnu-ar")
set(CMAKE_RANLIB "\${GCC_DIR}/bin/aarch64-none-linux-gnu-ranlib")
set(CMAKE_STRIP "\${GCC_DIR}/bin/aarch64-none-linux-gnu-strip")
set(CMAKE_SYSROOT \${SYSROOT})
set(CMAKE_FIND_ROOT_PATH \${SYSROOT})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(PKG_CONFIG_EXECUTABLE "${PKG_CONFIG}")
set(CMAKE_EXE_LINKER_FLAGS "-B\${SYSROOT}/usr/lib/aarch64-linux-gnu/ -L\${GCC_DIR}/aarch64-none-linux-gnu/lib64 -L\${SYSROOT}/usr/lib/aarch64-linux-gnu -L\${SYSROOT}/lib/aarch64-linux-gnu -B\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
set(CMAKE_SHARED_LINKER_FLAGS "-B\${SYSROOT}/usr/lib/aarch64-linux-gnu/ -L\${SYSROOT}/usr/lib/aarch64-linux-gnu -L\${SYSROOT}/lib/aarch64-linux-gnu -B\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
set(CMAKE_CXX_STANDARD_LIBRARIES "${CORE_DIR}/gcc92-stringstream-compat.o -lstdc++fs")
TCEOF
    else
        cat > ${CORE_DIR}/aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(SDK_DIR "${SDK_DIR}")
set(SYSROOT "${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc")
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
    fi

    if [ "$compiler" = "gcc9" ]; then
        cat > ${CORE_DIR}/gcc92-stringstream-compat.cpp << EOF
#include <sstream>
namespace std {
namespace __cxx11 {
template class basic_istringstream<char>;
template class basic_ostringstream<char>;
template class basic_stringstream<char>;
}
}
EOF
        "${SDK_DIR}/gcc-aarch64-9.2/bin/aarch64-none-linux-gnu-g++" --sysroot="${SYSROOT}" -O2 -std=gnu++17 \
            -c ${CORE_DIR}/gcc92-stringstream-compat.cpp -o ${CORE_DIR}/gcc92-stringstream-compat.o
    fi

    # Sysroot multiarch symlinks
    ln -sf ${SYSROOT}/usr/include/aarch64-linux-gnu/bits ${SYSROOT}/usr/include/bits 2>/dev/null || true
    ln -sf ${SYSROOT}/usr/include/aarch64-linux-gnu/sys ${SYSROOT}/usr/include/sys 2>/dev/null || true
    ln -sf ${SYSROOT}/usr/include/aarch64-linux-gnu/gnu ${SYSROOT}/usr/include/gnu 2>/dev/null || true
    ln -sf ${SYSROOT}/usr/include/aarch64-linux-gnu/asm ${SYSROOT}/usr/include/asm 2>/dev/null || true

    # Build
    export SDK_DIR="${SDK_DIR}"
    # -O3 explicitly: Release would append -O3 anyway; keep march/mtune here so
    # the final -O flag is never in doubt.
    export CFLAGS="-O3 -march=armv8-a+crc -mtune=cortex-a35"

    rm -rf "build-aarch64${out_suffix}"
    local build_dir="build-aarch64${out_suffix}"
    local openmp=ON
    if [ "$compiler" = "clang" ]; then
        # ThinLTO and the profile of 15 scenes from 14 games that ran on the console with Vulkan: 2-4% faster.
        # The profile comes from this recipe with "-fprofile-generate -fprofile-update=atomic" instead of
        # -fprofile-use. Code that changed since is built without it, so it only needs a new one when
        # the speed gain gets lost. The profile must not depend on the source folder (static-func-...).
        mkdir -p "${build_dir}"
        xz -dc "${ROOT_DIR}/patch/flycast-${tag}.profdata.xz" > "${build_dir}/flycast.profdata"
        CFLAGS="-O3 -mcpu=cortex-a35+crc+crypto -mno-outline-atomics -fno-plt -fno-strict-aliasing -flto=thin"
        CFLAGS+=" -fprofile-use=${CORE_DIR}/${build_dir}/flycast.profdata -mllvm -static-func-full-module-prefix=false"
        CFLAGS+=" -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date -Wno-backend-plugin"
        # Would need clang's own OpenMP library on the console
        openmp=OFF
    fi
    export CXXFLAGS="${CFLAGS}"

    cmake -B "${build_dir}" \
        -DCMAKE_TOOLCHAIN_FILE=aarch64-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DSDL2_DIR="${ROOT_DIR}/scripts/cmake/SDL2" \
        -DARCHITECTURE=arm64 \
        -DUSE_GLES=ON \
        -DUSE_GLES2=OFF \
        -DUSE_OPENMP=${openmp} \
        -DUSE_HOST_LIBZIP=ON \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        ${extra_cmake}

    make -C "${build_dir}" -j$(nproc)

    # Copy output
    mkdir -p "${OUTPUT_DIR}"
    local strip_bin
    if [ "$compiler" = "clang" ]; then
        strip_bin="${LLVM_BIN}/llvm-strip"
    elif [ "$compiler" = "gcc9" ]; then
        strip_bin="${SDK_DIR}/gcc-aarch64-9.2/bin/aarch64-none-linux-gnu-strip"
    else
        strip_bin="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip"
    fi
    cp "${build_dir}/flycast" "${OUTPUT_DIR}/flycast-${tag}${out_suffix}"
    ${strip_bin} "${OUTPUT_DIR}/flycast-${tag}${out_suffix}"

    echo "=== Done: flycast-${tag}${out_suffix} ==="
    ls -lh "${OUTPUT_DIR}/flycast-${tag}${out_suffix}"
}

# One binary per version carries both renderers (GLES and Vulkan); the render
# API is chosen in Flycast's settings. Vulkan needs the dArkOS g29p1 Mali
# driver + ICD on device (arkos4clone commit 641dc28 adds mali-select, mali.json
# and the WSI layer); v2.7 falls back to GLES when Vulkan init fails
# (core/wsi/switcher.cpp).

# Build v2.0 with GCC 8.3 + ALSA FIFO/time-stretch audio
build_version "v2.0" "gcc8" "" "-DUSE_VULKAN=ON" \
    "${ROOT_DIR}/patch/flycast-v2.0.patch" \
    "${ROOT_DIR}/patch/flycast-v2.0-soundtouch.patch"

# Build v2.7 with clang (ThinLTO, profile) + ALSA FIFO/time-stretch audio + speedups for the RK3326
# (dynarec, wait loops, sound thread, fewer Vulkan draws)
build_version "v2.7" "clang" "" "-DUSE_VULKAN=ON" \
    "${ROOT_DIR}/patch/flycast-v2.7.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-speed.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-input.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-vulkan-depth.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-wince-idle.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-vulkan-sort.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-direct-memory.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-fixed-registers.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-opengl.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-onchip-ram.patch" \
    "${ROOT_DIR}/patch/flycast-v2.7-defaults.patch"

echo "=== All flycast builds complete ==="
ls -lh "${OUTPUT_DIR}"/flycast-*
