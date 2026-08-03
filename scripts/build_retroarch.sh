#!/bin/bash
set -e

ROOT_DIR="$1"
CORE_NAME="RetroArch"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output/opt/retroarch"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
PATCH_FILE="${ROOT_DIR}/patch/RetroArch.patch"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 --branch v1.22.2 https://github.com/libretro/${CORE_NAME}.git
fi

cd "${CORE_DIR}"

if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    patch -Np1 < "${PATCH_FILE}" 2>/dev/null || true
fi

build_retroarch() {
    local arch=$1

    echo "=== Building RetroArch ${arch} ==="
    make clean 2>/dev/null || true

    source "${SDK_DIR}/environment-setup" "${arch}"

    if [ "$arch" = "aarch64" ]; then
        ./configure --host=aarch64-linux-gnu \
            --disable-caca --disable-mali_fbdev \
            --disable-opengl --disable-opengl_core --disable-opengl1 \
            --disable-qt --disable-sdl --disable-vg \
            --disable-vulkan --disable-vulkan_display \
            --disable-wayland --disable-x11 \
            --disable-jack --disable-pulse --disable-xrandr \
            --disable-winrawinput --disable-gdi \
            --disable-d3d10 --disable-d3d11 --disable-d3d12 \
            --disable-microphone \
            --enable-alsa --enable-egl --enable-freetype \
            --enable-kms --enable-networking --enable-odroidgo2 \
            --enable-opengles --enable-opengles3 \
            --enable-opengles3_1 --enable-opengles3_2 \
            --enable-ozone --enable-udev --enable-wifi
    else
        ./configure --host=arm-linux-gnueabihf \
            --disable-caca --disable-mali_fbdev \
            --disable-opengl --disable-opengl_core --disable-opengl1 \
            --disable-qt --disable-sdl --disable-vg \
            --disable-vulkan --disable-vulkan_display \
            --disable-wayland --disable-x11 \
            --disable-jack --disable-pulse --disable-xrandr \
            --disable-winrawinput --disable-gdi \
            --disable-d3d10 --disable-d3d11 --disable-d3d12 \
            --disable-microphone \
            --enable-alsa --enable-egl --enable-freetype \
            --enable-kms --enable-neon --enable-networking \
            --enable-odroidgo2 \
            --enable-opengles --enable-opengles3 \
            --enable-opengles3_1 --enable-opengles3_2 \
            --enable-ozone --enable-udev --enable-wifi
    fi

    make -j$(nproc) NEED_CXX_LINKER=1
    ${STRIP} retroarch

    mkdir -p "${OUTPUT_DIR}/bin"
    if [ "$arch" = "arm" ]; then
        cp retroarch "${OUTPUT_DIR}/bin/retroarch32"
    else
        cp retroarch "${OUTPUT_DIR}/bin/retroarch"
    fi

    # Video filters (use cross compiler directly)
    echo "=== Building video filters ==="
    cd gfx/video_filters
    make clean 2>/dev/null || true
    CFLAGS="" CXXFLAGS="" LDFLAGS="" ./configure
    make -j$(nproc) CC="${CC}" compiler="${CC}"
    mkdir -p "${OUTPUT_DIR}/bin/filters/video"
    cp *.so *.filt "${OUTPUT_DIR}/bin/filters/video/" 2>/dev/null || true
    cd ../..

    # Audio filters
    echo "=== Building audio filters ==="
    cd libretro-common/audio/dsp_filters
    make clean 2>/dev/null || true
    CFLAGS="" CXXFLAGS="" LDFLAGS="" ./configure
    make -j$(nproc) CC="${CC}" compiler="${CC}"
    mkdir -p "${OUTPUT_DIR}/bin/filters/audio"
    cp *.so *.dsp "${OUTPUT_DIR}/bin/filters/audio/" 2>/dev/null || true
    cd ../../..

    echo "=== Done ${arch} ==="
}

build_retroarch "aarch64"
build_retroarch "arm"

echo "=== Build Complete ==="
ls -lh "${OUTPUT_DIR}/bin/retroarch" "${OUTPUT_DIR}/bin/retroarch32"
