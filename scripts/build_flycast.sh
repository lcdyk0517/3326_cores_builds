#!/bin/bash
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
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
    local use_gcc9="$2"
    local patch_file="$3"

    echo "=== Building flycast ${tag} (GCC $( [ "$use_gcc9" = "1" ] && echo "9.2" || echo "8.3")) ==="
    cd "${CORE_DIR}"
    git reset --hard HEAD 2>/dev/null || true
    git clean -fd 2>/dev/null || true
    git -c url.https://github.com/.insteadof=git@github.com: fetch --depth 1 origin tag "${tag}" 2>/dev/null || \
        git -c url.https://github.com/.insteadof=git@github.com: fetch --depth 1 origin "${tag}"
    git checkout -f "${tag}" 2>&1 | tail -1
    git -c url.https://github.com/.insteadof=git@github.com: submodule update --init --recursive 2>&1 | tail -3

    # Apply patch
    if [ -f "${patch_file}" ]; then
        echo "Applying patch..."
        git apply "${patch_file}" 2>/dev/null || true
    fi

    # Write toolchain
    if [ "$use_gcc9" = "1" ]; then
        cat > ${CORE_DIR}/aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(SDK_DIR "\$ENV{SDK_DIR}")
set(SYSROOT "\${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc")
set(GCC_DIR "\${SDK_DIR}/gcc-aarch64-9.2")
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
set(PKG_CONFIG_EXECUTABLE "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-pkg-config")
set(CMAKE_EXE_LINKER_FLAGS "-L\${SYSROOT}/usr/lib/aarch64-linux-gnu -L\${SYSROOT}/lib/aarch64-linux-gnu -B\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
set(CMAKE_SHARED_LINKER_FLAGS "-L\${SYSROOT}/usr/lib/aarch64-linux-gnu -L\${SYSROOT}/lib/aarch64-linux-gnu -B\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
TCEOF
    else
        cat > ${CORE_DIR}/aarch64-toolchain.cmake << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(SDK_DIR "\$ENV{SDK_DIR}")
set(SYSROOT "\${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc")
set(CMAKE_C_COMPILER "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-gcc")
set(CMAKE_CXX_COMPILER "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-g++")
set(CMAKE_ASM_COMPILER "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-gcc")
set(CMAKE_AR "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-ar")
set(CMAKE_RANLIB "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-ranlib")
set(CMAKE_STRIP "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip")
set(CMAKE_SYSROOT \${SYSROOT})
set(CMAKE_FIND_ROOT_PATH \${SYSROOT})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(PKG_CONFIG_EXECUTABLE "\${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-pkg-config")
set(CMAKE_EXE_LINKER_FLAGS "-L\${SYSROOT}/usr/lib/aarch64-linux-gnu -L\${SYSROOT}/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
set(CMAKE_SHARED_LINKER_FLAGS "-L\${SYSROOT}/usr/lib/aarch64-linux-gnu -L\${SYSROOT}/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,\${SYSROOT}/lib/aarch64-linux-gnu")
TCEOF
    fi

    # Sysroot multiarch symlinks
    ln -sf ${SYSROOT}/usr/include/aarch64-linux-gnu/bits ${SYSROOT}/usr/include/bits 2>/dev/null || true
    ln -sf ${SYSROOT}/usr/include/aarch64-linux-gnu/sys ${SYSROOT}/usr/include/sys 2>/dev/null || true
    ln -sf ${SYSROOT}/usr/include/aarch64-linux-gnu/gnu ${SYSROOT}/usr/include/gnu 2>/dev/null || true
    ln -sf ${SYSROOT}/usr/include/aarch64-linux-gnu/asm ${SYSROOT}/usr/include/asm 2>/dev/null || true

    # Build
    export SDK_DIR="${SDK_DIR}"
    export CFLAGS="-O2 -march=armv8-a+crc -mtune=cortex-a35"
    export CXXFLAGS="${CFLAGS}"

    rm -rf build-aarch64
    cmake -B build-aarch64 \
        -DCMAKE_TOOLCHAIN_FILE=aarch64-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DUSE_GLES=ON \
        -DUSE_GLES2=OFF \
        -DUSE_VULKAN=OFF \
        -DUSE_OPENMP=ON \
        -DUSE_HOST_LIBZIP=ON \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5

    make -C build-aarch64 -j$(nproc)

    # Copy output
    mkdir -p "${OUTPUT_DIR}"
    local strip_bin
    if [ "$use_gcc9" = "1" ]; then
        strip_bin="${SDK_DIR}/gcc-aarch64-9.2/bin/aarch64-none-linux-gnu-strip"
    else
        strip_bin="${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip"
    fi
    cp build-aarch64/flycast "${OUTPUT_DIR}/flycast-${tag}"
    ${strip_bin} "${OUTPUT_DIR}/flycast-${tag}"

    echo "=== Done: flycast-${tag} ==="
    ls -lh "${OUTPUT_DIR}/flycast-${tag}"
}

# Build v2.0 with GCC 8.3
build_version "v2.0" "0" "${ROOT_DIR}/patch/flycast-v2.0.patch"

# Build v2.6 with GCC 9.2
build_version "v2.6" "1" "${ROOT_DIR}/patch/flycast-v2.6.patch"

echo "=== All flycast builds complete ==="
ls -lh "${OUTPUT_DIR}"/flycast-*
