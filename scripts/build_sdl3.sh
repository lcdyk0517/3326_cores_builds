#!/bin/bash
# SDL3 3.4.20 for the RK3326 handhelds, with Vulkan enabled, for aarch64 and armhf: the plain
# library, an RGA rotation variant per panel angle (rotate90/rotate180/rotate270), and "auto",
# one library that reads the panel angle from console_detect itself and needs no variant.
# These are the libraries the devices install from /home/ark/.quirks/rotate/sdl3 on boot.
# The plain 64-bit build is also installed under output/sdl3-stage (headers, CMake package and
# library) for programs built against SDL3 here, such as PPSSPP.
# SDL3_VARIANTS="rotate270 auto" limits the run to those variants (the plain one is "").
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
SDL_DIR="${ROOT_DIR}/SDL3-3.4.20"
PATCH_DIR="${ROOT_DIR}/patch/sdl3-patch"
OUTPUT_DIR="${ROOT_DIR}/output/opt/sdl3"
STAGE_DIR="${ROOT_DIR}/output/sdl3-stage"
EXT="4.20"
# This machine has 16 cores but under 8 GB of memory: a make per core runs out of it.
JOBS="${JOBS:-4}"
SDL3_VARIANTS="${SDL3_VARIANTS:-all}"

# Source tree: pristine tarball + git baseline (enables the checkout/clean
# variant workflow, same scheme as build_sdl2.sh)
if [ ! -d "${SDL_DIR}" ]; then
    cd "${ROOT_DIR}"
    if [ ! -f SDL3-3.4.20.tar.gz ]; then
        curl -fL --retry 3 -o SDL3-3.4.20.tar.gz.download \
            https://github.com/libsdl-org/SDL/releases/download/release-3.4.20/SDL3-3.4.20.tar.gz
        mv SDL3-3.4.20.tar.gz.download SDL3-3.4.20.tar.gz
    fi
    tar xzf SDL3-3.4.20.tar.gz
    cd SDL3-3.4.20
    git init -q
    git add -A
    git -c user.email=build@local -c user.name=build commit -qm "pristine SDL3 3.4.20"
fi

CMAKE_OPTS="-DCMAKE_BUILD_TYPE=Release \
    -DSDL_SHARED=ON -DSDL_STATIC=ON -DSDL_UNIX_CONSOLE_BUILD=ON \
    -DSDL_TEST_LIBRARY=OFF -DSDL_TESTS=OFF -DSDL_INSTALL_TESTS=OFF -DSDL_EXAMPLES=OFF \
    -DSDL_ALSA=ON -DSDL_ALSA_SHARED=ON \
    -DSDL_JACK=OFF -DSDL_PIPEWIRE=OFF \
    -DSDL_PULSEAUDIO=ON -DSDL_PULSEAUDIO_SHARED=ON \
    -DSDL_SNDIO=OFF -DSDL_OSS=OFF -DSDL_DISKAUDIO=OFF -DSDL_DUMMYAUDIO=OFF \
    -DSDL_X11=OFF -DSDL_WAYLAND=OFF -DSDL_VULKAN=ON -DSDL_VIVANTE=OFF \
    -DSDL_OPENGL=OFF -DSDL_OPENGLES=ON \
    -DSDL_KMSDRM=ON -DSDL_KMSDRM_SHARED=ON -DSDL_ROCKCHIP=ON \
    -DSDL_HIDAPI=ON -DSDL_HIDAPI_JOYSTICK=ON \
    -DSDL_LIBUDEV=ON -DSDL_DBUS=OFF -DSDL_IBUS=OFF \
    -DSDL_PTHREADS=ON -DSDL_PTHREADS_SEM=ON \
    -DSDL_LIBC=ON -DSDL_GCC_ATOMICS=ON \
    -DSDL_RPATH=OFF"

build_variant() {
    local arch="$1"
    local variant="$2"
    local patches="$3"

    # skip if this variant was already produced
    local outfile="${OUTPUT_DIR}/${arch}/libSDL3.so.0.${EXT}"
    [ -n "${variant}" ] && outfile="${outfile}.${variant}"
    if [ -e "${outfile}" ]; then
        echo "=== Skip: ${arch}-bit ${variant} (exists) ==="; return 0
    fi

    echo "=== Building SDL3 ${arch}-bit ${variant} ==="

    cd "${SDL_DIR}"
    git checkout -- . 2>/dev/null || true
    git clean -fd

    for p in ${patches}; do
        patch -Np1 < "${PATCH_DIR}/${p}"
    done

    if [[ "${arch}" == "64" ]]; then
        setup_sdk_environment aarch64
        local sysroot="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
        local multiarch="aarch64-linux-gnu"
        local processor="aarch64"
    else
        setup_sdk_environment arm
        local sysroot="${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"
        local multiarch="arm-linux-gnueabihf"
        local processor="arm"
    fi

    # The sysroot's libgbm.so is a symlink chain into the Mali blob; SDL3's
    # FindLibraryAndSONAME would embed the blob filename as the runtime
    # dlopen name. Hijack GBM_LIB with a real file named libgbm.so (same
    # scheme as before) so the embedded name is the one the device has.
    mkdir -p "${ROOT_DIR}/sdl3-fakelib"
    local gbm_blob
    gbm_blob="$(readlink -f "${sysroot}/usr/lib/${multiarch}/libgbm.so")"
    ln -f "${gbm_blob}" "${ROOT_DIR}/sdl3-fakelib/libgbm.so" 2>/dev/null || \
        cp -p "${gbm_blob}" "${ROOT_DIR}/sdl3-fakelib/libgbm.so"

    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
    export CXXFLAGS="${CFLAGS}"
    # NOTE: -lrga for the rotate variants is injected by the 0004 patch into
    # sdl_shared_link_options(); adding it via LDFLAGS as well breaks the
    # link (the SDK's ld rejects --no-undefined when -lrga rides in
    # CMAKE_SHARED_LINKER_FLAGS).

    # PKG-CONFIG: the SDK's arm environment-setup exports the AARCH64
    # pkg-config (a shared SDK quirk), which injects AARCH64 include paths
    # into every pkg-config-driven compile — the 32-bit compiler then parses
    # aarch64 glibc headers and dies on _Float64x. Use the host pkg-config
    # with the target sysroot instead, for both arches.
    unset PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
    export PKG_CONFIG_LIBDIR="${sysroot}/usr/lib/${multiarch}/pkgconfig:${sysroot}/usr/share/pkgconfig"
    export PKG_CONFIG_SYSROOT_DIR="${sysroot}"

    rm -rf build && mkdir build && cd build
    cmake .. ${CMAKE_OPTS} \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=${processor} \
        -DGBM_LIB="${ROOT_DIR}/sdl3-fakelib/libgbm.so" \
        -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config

    make -j"${JOBS}"

    mkdir -p "${OUTPUT_DIR}/${arch}"
    local out="${OUTPUT_DIR}/${arch}/libSDL3.so.0.${EXT}"
    if [ -z "${variant}" ]; then
        cp libSDL3.so.0.${EXT} "${out}"
    else
        cp libSDL3.so.0.${EXT} "${out}.${variant}"
    fi
    ${STRIP} "${out}"*

    # The stage other programs compile against: headers, the CMake package and the plain
    # library, stripped like the shipped one. (cmake --install --strip would use the host strip.)
    if [ -z "${variant}" ] && [ "${arch}" = 64 ]; then
        rm -rf "${STAGE_DIR}"
        cmake --install . --prefix "${STAGE_DIR}" > install.log
        ${STRIP} "${STAGE_DIR}/lib/libSDL3.so.0.${EXT}"
    fi

    echo "=== Done: ${arch}-bit ${variant} ==="
}

P0="sdl3-patch-0001-egl.patch sdl3-patch-0002-disable-mouse-cursor.patch"
# 0010 turns the compile-time 90-degree rotation into a runtime one: the angle comes from
# console_detect -o at video init, so "auto" behaves like the matching rotate variant on every
# handheld and like the plain library where no rotation is reported.
RUNTIME="sdl3-patch-0010-kmsdrm-runtime-rotation.patch"

build() {
    local arch="$1" variant="$2"
    if [[ "${SDL3_VARIANTS}" != all && " ${SDL3_VARIANTS} " != *" ${variant:-plain} "* ]]; then
        echo "=== Skipping SDL3 ${arch}-bit ${variant:-plain} ==="
        return
    fi
    build_variant "${arch}" "${variant}" "$3"
}

for arch in 64 32; do
    build ${arch} "" "${P0}"
    build ${arch} "rotate270" "${P0} sdl3-patch-0004-kmsdrm-rotate270.patch sdl3-patch-0009-kmsdrm-plane-srcsize.patch"
    build ${arch} "rotate180" "${P0} sdl3-patch-0004-kmsdrm-rotate270.patch sdl3-patch-0007-rotate180.patch sdl3-patch-0009-kmsdrm-plane-srcsize.patch"
    build ${arch} "rotate90" "${P0} sdl3-patch-0004-kmsdrm-rotate270.patch sdl3-patch-0007-rotate180.patch sdl3-patch-0008-rotate90.patch sdl3-patch-0009-kmsdrm-plane-srcsize.patch"
    build ${arch} "auto" "${P0} sdl3-patch-0004-kmsdrm-rotate270.patch sdl3-patch-0007-rotate180.patch sdl3-patch-0008-rotate90.patch sdl3-patch-0009-kmsdrm-plane-srcsize.patch ${RUNTIME}"
done

echo "=== All SDL3 builds complete ==="
ls -lh "${OUTPUT_DIR}/64/"
ls -lh "${OUTPUT_DIR}/32/"
# Show what each rotate/auto build loads GBM as, whether it carries the RGA, and whether it
# reads the panel angle itself.
for arch in 64 32; do
    for out in "${OUTPUT_DIR}/${arch}"/libSDL3.so.0.${EXT}*; do
        [[ "${out}" == *.auto || "${out}" == *.rotate* ]] || continue
        printf '%s/%s: GBM from %s, RGA %s, console_detect %s\n' "${arch}" "$(basename "${out}")" \
            "$(strings -a "${out}" | grep -o 'libgbm\.so[.0-9]*\|libmali[A-Za-z0-9._-]*' | sort -u | tr '\n' ' ')" \
            "$(strings -a "${out}" | grep -c 'rga blit')" \
            "$(strings -a "${out}" | grep -c 'console_detect -o')"
    done
done
