#!/bin/bash
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
CORE_DIR="${ROOT_DIR}/retrorun"
OUTPUT_DIR="${ROOT_DIR}/output/opt/retrorun"
PATCH_FILE="${ROOT_DIR}/patch/retrorun.patch"
RETRORUN_COMMIT="0ea15c2210913bdc2466ed4901f9d860d72c0834"

# Clone if needed
if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0="url.https://github.com/.insteadof"
    export GIT_CONFIG_VALUE_0="git@github.com:"
    git init retrorun
    cd retrorun
    git remote add origin https://github.com/navy1978/retrorun.git
    git fetch --depth 1 origin ${RETRORUN_COMMIT}
    git checkout FETCH_HEAD
    git submodule update --init --recursive
fi

cd "${CORE_DIR}"
git checkout -- . 2>/dev/null || true
git clean -fd

# Apply patch
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    git apply "${PATCH_FILE}"
fi

mkdir -p "${OUTPUT_DIR}"

# Build SDL2 versions
for arch in 64 32; do
    echo "=== Building retrorun SDL2 ${arch}-bit ==="

    if [[ "${arch}" == "64" ]]; then
        source "${SDK_DIR}/environment-setup" aarch64
        export SDL_CFLAGS="-I${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr/include/SDL2 -D_REENTRANT"
    else
        source "${SDK_DIR}/environment-setup" arm
        export SDL_CFLAGS="-I${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc/usr/include/SDL2 -D_REENTRANT"
    fi

    export CC CXX AR RANLIB STRIP PKG_CONFIG
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
    export CXXFLAGS="${CFLAGS}"
    export LDFLAGS="${LDFLAGS} -lstdc++fs"
    export SDL_LIBS="-lSDL2"

    make -C build/linux-sdl -f Makefile config=release clean 2>/dev/null || true
    make -C build/linux-sdl -f Makefile config=release -j$(nproc)

    if [[ "${arch}" == "64" ]]; then
        cp retrorun-sdl2 "${OUTPUT_DIR}/retrorunsdl"
        ${STRIP} "${OUTPUT_DIR}/retrorunsdl"
    else
        cp retrorun-sdl2 "${OUTPUT_DIR}/retrorunsdl32"
        ${STRIP} "${OUTPUT_DIR}/retrorunsdl32"
    fi

    echo "=== Done: SDL2 ${arch}-bit ==="
done

# Build go2 (native DRM) versions
for arch in 64 32; do
    echo "=== Building retrorun go2 (DRM) ${arch}-bit ==="

    if [[ "${arch}" == "64" ]]; then
        source "${SDK_DIR}/environment-setup" aarch64
    else
        source "${SDK_DIR}/environment-setup" arm
    fi

    export CC CXX AR RANLIB STRIP PKG_CONFIG
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
    export CXXFLAGS="${CFLAGS}"
    export LDFLAGS="${LDFLAGS} -lstdc++fs"

    make -C build/gmake -f Makefile config=release clean 2>/dev/null || true
    make -C build/gmake -f Makefile config=release -j$(nproc)

    if [[ "${arch}" == "64" ]]; then
        cp retrorun "${OUTPUT_DIR}/retrorun"
        ${STRIP} "${OUTPUT_DIR}/retrorun"
    else
        cp retrorun "${OUTPUT_DIR}/retrorun32"
        ${STRIP} "${OUTPUT_DIR}/retrorun32"
    fi

    echo "=== Done: go2 ${arch}-bit ==="
done

echo "=== All retrorun builds complete ==="
ls -lh "${OUTPUT_DIR}/"
