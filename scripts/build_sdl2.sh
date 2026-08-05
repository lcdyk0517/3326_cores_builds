#!/bin/bash
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
SDL_DIR="${ROOT_DIR}/SDL"
PATCH_DIR="${ROOT_DIR}/patch/sdl2-patch"
OUTPUT_DIR="${ROOT_DIR}/output/opt/sdl2"
SDL_COMMIT="5d249570393f7a37e037abf22cd6012a4cc56a71"
EXT="3200.10"

build_variant() {
    local arch="$1"    # 64 or 32
    local variant="$2" # norotate, rotate270, rotate180, rotate90
    local patches="$3" # space-separated patch list

    echo "=== Building SDL2 ${arch}-bit ${variant} ==="

    cd "${SDL_DIR}"
    git checkout -- . 2>/dev/null || true
    git clean -fd

    # Apply patches
    for p in ${patches}; do
        echo "Applying ${p}..."
        patch -Np1 < "${PATCH_DIR}/${p}"
    done

    # Apply joystick fix if available
    git checkout 528b71284f491bcb6ecfd4ab7e00d37b296bd621 -- src/joystick/SDL_gamecontroller.c 2>/dev/null || true
    git revert -n e5024fae3decb724e397d3c9dbcb744d8c79aac1 2>/dev/null || true

    if [[ "${arch}" == "64" ]]; then
        # 64-bit: cmake
        source "${SDK_DIR}/environment-setup" aarch64
        export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
        export CXXFLAGS="${CFLAGS}"
        if [[ "${variant}" == "rotate270" || "${variant}" == "rotate180" || "${variant}" == "rotate90" ]]; then
            export LDFLAGS="--sysroot=${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc -L${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr/lib/aarch64-linux-gnu -L${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr/lib -L${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/lib/aarch64-linux-gnu -lrga"
        else
            export LDFLAGS="--sysroot=${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc -L${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr/lib/aarch64-linux-gnu -L${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr/lib -L${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/lib/aarch64-linux-gnu"
        fi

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

        mkdir -p "${OUTPUT_DIR}/64"
        cp libSDL2-2.0.so.0.${EXT} "${OUTPUT_DIR}/64/libSDL2-2.0.so.0.${EXT}.${variant}"
        ${STRIP} "${OUTPUT_DIR}/64/libSDL2-2.0.so.0.${EXT}.${variant}"

    else
        # 32-bit: cmake with arm toolchain
        source "${SDK_DIR}/environment-setup" arm
        export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
        export CXXFLAGS="${CFLAGS}"
        if [[ "${variant}" == "rotate270" || "${variant}" == "rotate180" || "${variant}" == "rotate90" ]]; then
            export LDFLAGS="--sysroot=${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc -L${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc/usr/lib/arm-linux-gnueabihf -L${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc/usr/lib -L${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc/lib/arm-linux-gnueabihf -lrga"
        else
            export LDFLAGS="--sysroot=${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc -L${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc/usr/lib/arm-linux-gnueabihf -L${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc/usr/lib -L${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc/lib/arm-linux-gnueabihf"
        fi

        rm -rf build && mkdir build && cd build
        cmake .. \
            -DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_SYSTEM_NAME=Linux \
            -DCMAKE_SYSTEM_PROCESSOR=arm \
            -DCMAKE_INSTALL_PREFIX=/usr/lib/arm-linux-gnueabihf \
            -DCMAKE_INSTALL_LIBDIR="/usr/lib/arm-linux-gnueabihf" \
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

        mkdir -p "${OUTPUT_DIR}/32"
        cp libSDL2-2.0.so.0.${EXT} "${OUTPUT_DIR}/32/libSDL2-2.0.so.0.${EXT}.${variant}"
        ${STRIP} "${OUTPUT_DIR}/32/libSDL2-2.0.so.0.${EXT}.${variant}"
    fi

    echo "=== Done: ${arch}-bit ${variant} ==="
}

# Build all variants
build_variant 64 norotate "sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch"
build_variant 64 rotate270 "sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch"
build_variant 64 rotate180 "sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch sdl2-patch-0007-rotate180.patch"
build_variant 64 rotate90 "sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch sdl2-patch-0007-rotate180.patch sdl2-patch-0008-rotate90.patch"

build_variant 32 norotate "sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch"
build_variant 32 rotate270 "sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch"
build_variant 32 rotate180 "sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch sdl2-patch-0007-rotate180.patch"
build_variant 32 rotate90 "sdl2-patch-0001-egl.patch sdl2-patch-0002-disable-mouse-cursor.patch sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch sdl2-patch-0007-rotate180.patch sdl2-patch-0008-rotate90.patch"

echo "=== All builds complete ==="
ls -lh "${OUTPUT_DIR}/64/"
ls -lh "${OUTPUT_DIR}/32/"
