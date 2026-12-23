#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
SDL_DIR="${ROOT_DIR}/drastic_SDL"
PATCH_DIR="${ROOT_DIR}/patch/drastic-patch"
OUTPUT_DIR="${ROOT_DIR}/output/opt/drastic-kk"
SDL_COMMIT="5d249570393f7a37e037abf22cd6012a4cc56a71"
EXT="3200.10"

# Clone if needed
if [ ! -d "${SDL_DIR}" ]; then
    cd "${ROOT_DIR}"
    git init drastic_SDL
    cd drastic_SDL
    git remote add origin https://github.com/libsdl-org/SDL
    git fetch --depth 1 origin ${SDL_COMMIT}
    git checkout FETCH_HEAD
fi

build_variant() {
    local variant="$1"
    local patches="$2"

    echo "=== Building drastic-kk ${variant} ==="

    cd "${SDL_DIR}"
    git checkout -- . 2>/dev/null || true
    git clean -fd

    for p in ${patches}; do
        patch -Np1 < "${PATCH_DIR}/${p}"
    done

    setup_sdk_environment aarch64
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
    export CXXFLAGS="${CFLAGS}"
    export LDFLAGS="${LDFLAGS} -lrga -lfreeimage -lSDL2_ttf -lSDL2_image -ljson-c"

    rm -rf build && mkdir build && cd build
    cmake .. \
        -DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
        -DCMAKE_INSTALL_PREFIX=/usr/lib/aarch64-linux-gnu \
        -DCMAKE_INSTALL_LIBDIR="/usr/lib/aarch64-linux-gnu" \
        -DSDL_STATIC=OFF \
        -DSDL_LIBC=ON \
        -DSDL_GCC_ATOMICS=ON \
        -DSDL_ALTIVEC=OFF \
        -DSDL_OSS=OFF \
        -DSDL_ALSA=ON \
        -DSDL_ALSA_SHARED=ON \
        -DSDL_JACK=OFF \
        -DSDL_JACK_SHARED=OFF \
        -DSDL_ESD=OFF \
        -DSDL_ESD_SHARED=OFF \
        -DSDL_ARTS=OFF \
        -DSDL_ARTS_SHARED=OFF \
        -DSDL_NAS=OFF \
        -DSDL_NAS_SHARED=OFF \
        -DSDL_LIBSAMPLERATE=ON \
        -DSDL_LIBSAMPLERATE_SHARED=OFF \
        -DSDL_SNDIO=OFF \
        -DSDL_DISKAUDIO=OFF \
        -DSDL_DUMMYAUDIO=OFF \
        -DSDL_WAYLAND=OFF \
        -DSDL_WAYLAND_QT_TOUCH=OFF \
        -DSDL_WAYLAND_SHARED=OFF \
        -DSDL_COCOA=OFF \
        -DSDL_DIRECTFB=OFF \
        -DSDL_VIVANTE=OFF \
        -DSDL_DIRECTFB_SHARED=OFF \
        -DSDL_FUSIONSOUND=OFF \
        -DSDL_FUSIONSOUND_SHARED=OFF \
        -DSDL_DUMMYVIDEO=OFF \
        -DSDL_PTHREADS=ON \
        -DSDL_PTHREADS_SEM=ON \
        -DSDL_DIRECTX=OFF \
        -DSDL_CLOCK_GETTIME=OFF \
        -DSDL_RPATH=OFF \
        -DSDL_RENDER_D3D=OFF \
        -DSDL_X11=OFF \
        -DSDL_OPENGLES=ON \
        -DSDL_VULKAN=OFF \
        -DSDL_KMSDRM=ON \
        -DSDL_PULSEAUDIO=ON

    make -j$(nproc)

    mkdir -p "${OUTPUT_DIR}"
    if [ -z "${variant}" ]; then
        cp libSDL2-2.0.so.0.${EXT} "${OUTPUT_DIR}/libSDL2-2.0.so.0.${EXT}"
    else
        cp libSDL2-2.0.so.0.${EXT} "${OUTPUT_DIR}/libSDL2-2.0.so.0.${EXT}.${variant}"
    fi
    ${STRIP} "${OUTPUT_DIR}"/libSDL2-2.0.so.0.${EXT}*

    echo "=== Done: ${variant} ==="
}

P0="drastic-kk-patch-0001-arkos.patch drastic-kk-patch-0002-drastic-opt.patch drastic-kk-patch-0003-fix-cmake-includes.patch"

build_variant "" "${P0}"
build_variant "rotate270" "${P0} drastic-kk-patch-0004-rotate270.patch"
build_variant "rotate180" "${P0} drastic-kk-patch-0004-rotate270.patch drastic-kk-patch-0005-rotate180.patch"
build_variant "rotate90" "${P0} drastic-kk-patch-0004-rotate270.patch drastic-kk-patch-0005-rotate180.patch drastic-kk-patch-0006-rotate90.patch"

echo "=== All drastic-kk builds complete ==="
ls -lh "${OUTPUT_DIR}/"
