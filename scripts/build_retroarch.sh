#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="RetroArch"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output/opt/retroarch"
require_sdk
PATCH_FILE="${ROOT_DIR}/patch/RetroArch.patch"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 --branch v1.22.2 https://github.com/libretro/${CORE_NAME}.git
fi

cd "${CORE_DIR}"

if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    if git apply --check "${PATCH_FILE}" 2>/dev/null; then
        git apply "${PATCH_FILE}"
    elif ! git apply --reverse --check "${PATCH_FILE}" 2>/dev/null; then
        echo "Error: RetroArch device patch does not match the source tree." >&2
        exit 1
    fi
fi

# RetroArch dlopens libvulkan.so.1 at runtime (vulkan_symbol_wrapper), but its
# configure also links -lvulkan, which the SDK sysroot lacks. Treat Vulkan as
# available without linking it so the video driver can be switched in settings.
if grep -q "check_lib '' VULKAN -lvulkan vkCreateInstance" qb/config.libs.sh; then
    sed -i "s|check_lib '' VULKAN -lvulkan vkCreateInstance|[ \"\$HAVE_VULKAN\" != 'no' ] \&\& HAVE_VULKAN=yes|" qb/config.libs.sh
fi

# libavdevice only feeds RetroArch's camera driver and is not on the device
# image, so the binary would fail to start; keep the rest of FFmpeg.
sed -i "s|^   check_val '' AVDEVICE -lavdevice.*|   HAVE_AVDEVICE=no|" qb/config.libs.sh

build_retroarch() {
    local arch=$1

    echo "=== Building RetroArch ${arch} ==="
    make clean 2>/dev/null || true

    setup_sdk_environment "${arch}"
    # Quickbuild uses PKG_CONF_PATH rather than the usual PKG_CONFIG.
    export PKG_CONF_PATH="${PKG_CONFIG}"
    # Quickbuild's initial compiler probe does not use CFLAGS/LDFLAGS.
    export CC="${CC} ${LDFLAGS}" CXX="${CXX} ${LDFLAGS}"

    if [ "$arch" = "aarch64" ]; then
        ./configure --host=aarch64-linux-gnu \
            --disable-caca --disable-mali_fbdev \
            --disable-opengl --disable-opengl_core --disable-opengl1 \
            --disable-qt --disable-sdl --disable-vg \
            --disable-wayland --disable-x11 \
            --disable-jack --disable-pulse --disable-xrandr \
            --disable-winrawinput --disable-gdi \
            --disable-d3d10 --disable-d3d11 --disable-d3d12 \
            --disable-microphone \
            --enable-alsa --enable-egl --enable-freetype \
            --enable-kms --enable-networking --enable-odroidgo2 \
            --enable-opengles --enable-opengles3 \
            --enable-opengles3_1 --enable-opengles3_2 \
            --enable-ozone --enable-udev --enable-wifi \
            --enable-vulkan --enable-vulkan_display
    else
        ./configure --host=arm-linux-gnueabihf \
            --disable-caca --disable-mali_fbdev \
            --disable-opengl --disable-opengl_core --disable-opengl1 \
            --disable-qt --disable-sdl --disable-vg \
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
            --enable-ozone --enable-udev --enable-wifi \
            --enable-vulkan --enable-vulkan_display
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
