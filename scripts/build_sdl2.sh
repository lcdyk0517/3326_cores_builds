#!/bin/bash
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
SDL_DIR="${ROOT_DIR}/SDL"
PATCH_DIR="${ROOT_DIR}/patch/sdl2-patch"
OUTPUT_DIR="${ROOT_DIR}/output/opt/sdl2"
SDL_COMMIT="5d249570393f7a37e037abf22cd6012a4cc56a71"
EXT="3200.10"

# Clone if needed
if [ ! -d "${SDL_DIR}" ]; then
    cd "${ROOT_DIR}"
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0="url.https://github.com/.insteadof"
    export GIT_CONFIG_VALUE_0="git@github.com:"
    git init SDL
    cd SDL
    git remote add origin https://github.com/libsdl-org/SDL
    git fetch --depth 1 origin ${SDL_COMMIT}
    git checkout FETCH_HEAD
fi

CMAKE_OPTS="-DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DSDL_STATIC=OFF -DSDL_LIBC=ON -DSDL_GCC_ATOMICS=ON -DSDL_ALTIVEC=OFF \
    -DSDL_OSS=OFF -DSDL_ALSA=ON -DSDL_ALSA_SHARED=ON -DSDL_JACK=OFF \
    -DSDL_ESD=OFF -DSDL_ARTS=OFF -DSDL_NAS=OFF -DSDL_LIBSAMPLERATE=ON \
    -DSDL_SNDIO=OFF -DSDL_DISKAUDIO=OFF -DSDL_DUMMYAUDIO=OFF \
    -DSDL_WAYLAND=OFF -DSDL_COCOA=OFF -DSDL_DIRECTFB=OFF -DSDL_VIVANTE=OFF \
    -DSDL_FUSIONSOUND=OFF -DSDL_DUMMYVIDEO=OFF -DSDL_PTHREADS=ON \
    -DSDL_DIRECTX=OFF -DSDL_CLOCK_GETTIME=OFF -DSDL_RPATH=OFF \
    -DSDL_RENDER_D3D=OFF -DSDL_X11=OFF -DSDL_OPENGLES=ON -DSDL_VULKAN=OFF \
    -DSDL_KMSDRM=ON -DSDL_PULSEAUDIO=ON"

build_variant() {
    local arch="$1"
    local variant="$2"
    local patches="$3"

    echo "=== Building SDL2 ${arch}-bit ${variant} ==="

    cd "${SDL_DIR}"
    git checkout -- . 2>/dev/null || true
    git clean -fd

    for p in ${patches}; do
        patch -Np1 < "${PATCH_DIR}/${p}"
    done

    if [[ "${arch}" == "64" ]]; then
        source "${SDK_DIR}/environment-setup" aarch64
        local prefix="/usr/lib/aarch64-linux-gnu"
        local processor="aarch64"
    else
        source "${SDK_DIR}/environment-setup" arm
        local prefix="/usr/lib/arm-linux-gnueabihf"
        local processor="arm"
    fi

    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
    export CXXFLAGS="${CFLAGS}"
    if [[ "${variant}" == "rotate"* ]]; then
        export LDFLAGS="${LDFLAGS} -lrga"
    fi

    rm -rf build && mkdir build && cd build
    cmake .. ${CMAKE_OPTS} \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=${processor} \
        -DCMAKE_INSTALL_PREFIX=${prefix}

    make -j$(nproc)

    mkdir -p "${OUTPUT_DIR}/${arch}"
    local out="${OUTPUT_DIR}/${arch}/libSDL2-2.0.so.0.${EXT}"
    if [ -z "${variant}" ]; then
        cp libSDL2-2.0.so.0.${EXT} "${out}"
    else
        cp libSDL2-2.0.so.0.${EXT} "${out}.${variant}"
    fi
    ${STRIP} "${out}"*

    echo "=== Done: ${arch}-bit ${variant} ==="
}

P0="sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch"

for arch in 64 32; do
    build_variant ${arch} "" "${P0}"
    build_variant ${arch} "rotate270" "${P0} sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch"
    build_variant ${arch} "rotate180" "${P0} sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch sdl2-patch-0007-rotate180.patch"
    build_variant ${arch} "rotate90" "${P0} sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch sdl2-patch-0007-rotate180.patch sdl2-patch-0008-rotate90.patch"
done

echo "=== All SDL2 builds complete ==="
ls -lh "${OUTPUT_DIR}/64/"
ls -lh "${OUTPUT_DIR}/32/"
