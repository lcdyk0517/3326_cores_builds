#!/bin/bash
# SDL2 2.32.10 for the RK3326 handhelds, with Vulkan enabled, for aarch64 and armhf: the plain
# library, an RGA rotation variant per panel angle (rotate90/rotate180/rotate270), and "auto",
# one library that reads the panel angle from console_detect itself and needs no variant.
# These are the libraries the devices install from /home/ark/.quirks/rotate/sdl2 on boot.
# SDL2_VARIANTS="rotate270 auto" limits the run to those variants (the plain one is "").
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
SDL_DIR="${ROOT_DIR}/SDL"
PATCH_DIR="${ROOT_DIR}/patch/sdl2-patch"
OUTPUT_DIR="${ROOT_DIR}/output/opt/sdl2"
SDL_COMMIT="5d249570393f7a37e037abf22cd6012a4cc56a71"
EXT="3200.10"
# This machine has 16 cores but under 8 GB of memory: a make per core runs out of it.
JOBS="${JOBS:-4}"
SDL2_VARIANTS="${SDL2_VARIANTS:-all}"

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
    -DSDL_RENDER_D3D=OFF -DSDL_X11=OFF -DSDL_OPENGLES=ON -DSDL_VULKAN=ON \
    -DSDL_KMSDRM=ON -DSDL_PULSEAUDIO=ON -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config"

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
        setup_sdk_environment aarch64
        local prefix="/usr/lib/aarch64-linux-gnu"
        local processor="aarch64"
    else
        setup_sdk_environment arm
        local prefix="/usr/lib/arm-linux-gnueabihf"
        local processor="arm"
    fi

    # The SDK's arm env-setup exports the AARCH64 pkg-config wrapper, whose
    # libdir injects AARCH64 glibc headers into 32-bit compiles (_Float128
    # errors). Sanitize: host pkg-config + this arch's sysroot.
    unset PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
    export PKG_CONFIG_LIBDIR="${SYSROOT}/usr/lib/${prefix##*/}/pkgconfig:${SYSROOT}/usr/share/pkgconfig:${SYSROOT}/usr/lib/pkgconfig"
    export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"

    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
    export CXXFLAGS="${CFLAGS}"
    # The rotate variants and "auto" carry the RGA rotation and need librga to link.
    if [[ "${variant}" == "rotate"* || "${variant}" == "auto" ]]; then
        export LDFLAGS="${LDFLAGS} -lrga"
    fi

    rm -rf build && mkdir build && cd build
    cmake .. ${CMAKE_OPTS} \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=${processor} \
        -DCMAKE_INSTALL_PREFIX=${prefix}

    make -j"${JOBS}"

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
# The RGA rotation, 270 degrees as it comes. 0010 keeps Vulkan windows out of it: they present
# through VK_KHR_display and get no GBM device, which the RGA buffers are allocated from.
RGA="sdl2-patch-0004-odroidgoa-kmsdrm.patch sdl2-patch-0005-odroidgoa-rotate-cursor.patch"
GUARD="sdl2-patch-0010-kmsdrm-skip-rga-for-vulkan.patch"
# 0011 turns the compile-time 90-degree rotation into a runtime one: the angle comes from
# console_detect -o at video init, so "auto" behaves like the matching rotate variant on every
# handheld and like the plain library where no rotation is reported.
RUNTIME="sdl2-patch-0011-kmsdrm-runtime-rotation.patch"

build() {
    local arch="$1" variant="$2"
    if [[ "${SDL2_VARIANTS}" != all && " ${SDL2_VARIANTS} " != *" ${variant:-plain} "* ]]; then
        echo "=== Skipping SDL2 ${arch}-bit ${variant:-plain} ==="
        return
    fi
    build_variant "${arch}" "${variant}" "$3"
}

for arch in 64 32; do
    build ${arch} "" "${P0}"
    build ${arch} "rotate270" "${P0} ${RGA} ${GUARD}"
    build ${arch} "rotate180" "${P0} ${RGA} sdl2-patch-0007-rotate180.patch ${GUARD}"
    build ${arch} "rotate90" "${P0} ${RGA} sdl2-patch-0007-rotate180.patch sdl2-patch-0008-rotate90.patch ${GUARD}"
    build ${arch} "auto" "${P0} ${RGA} sdl2-patch-0007-rotate180.patch sdl2-patch-0008-rotate90.patch ${GUARD} ${RUNTIME}"
done

echo "=== All SDL2 builds complete ==="
ls -lh "${OUTPUT_DIR}/64/"
ls -lh "${OUTPUT_DIR}/32/"
# The GBM library KMSDRM loads at runtime is whatever this build host's libgbm.so resolves to;
# it has to be a name the devices have, so show it.
for arch in 64 32; do
    for out in "${OUTPUT_DIR}/${arch}"/libSDL2-2.0.so.0.${EXT}*; do
        [[ "${out}" == *.auto || "${out}" == *.rotate* ]] || continue
        printf '%s/%s: GBM from %s, RGA %s, console_detect %s\n' "${arch}" "$(basename "${out}")" \
            "$(strings -a "${out}" | grep -o 'libgbm\.so[.0-9]*\|libmali[A-Za-z0-9._-]*' | sort -u | tr '\n' ' ')" \
            "$(strings -a "${out}" | grep -c 'rga blit')" \
            "$(strings -a "${out}" | grep -c 'console_detect -o')"
    done
done
