#!/bin/bash
# SDL2/SDL3 satellite libraries (ttf/image/mixer) for RK3326, 64+32 bit.
# SDL3 base is installed into the SDK sysroot first (proper cmake configs)
# so the SDL3 satellites can find_package(SDL3). Codec deps are VENDORED
# (the repos' external/ submodules) — the sysroot has almost no codec dev
# headers. PKG_CONFIG is sanitized per arch (the SDK's arm env-setup
# exports the AARCH64 pkg-config — pollutes include paths otherwise).
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
OUT2="${ROOT_DIR}/output/opt/sdl2"
OUT3="${ROOT_DIR}/output/opt/sdl3"
ensure_git_source "${ROOT_DIR}/SDL3-3.4.10" https://github.com/libsdl-org/SDL.git release-3.4.10
ensure_git_source "${ROOT_DIR}/SDL3_ttf-3.2.2" https://github.com/libsdl-org/SDL_ttf.git release-3.2.2
ensure_git_source "${ROOT_DIR}/SDL3_image-3.4.6" https://github.com/libsdl-org/SDL_image.git release-3.4.6 recursive
ensure_git_source "${ROOT_DIR}/SDL3_mixer-3.2.4" https://github.com/libsdl-org/SDL_mixer.git release-3.2.4 recursive
ensure_git_source "${ROOT_DIR}/SDL2_ttf-2.24.0" https://github.com/libsdl-org/SDL_ttf.git release-2.24.0
ensure_git_source "${ROOT_DIR}/SDL2_image-2.8.12" https://github.com/libsdl-org/SDL_image.git release-2.8.12 recursive
ensure_git_source "${ROOT_DIR}/SDL2_mixer-2.8.2" https://github.com/libsdl-org/SDL_mixer.git release-2.8.2 recursive
BUILDFLAGS="-O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"

env_arch() {
    local arch="$1"
    if [ "${arch}" = "64" ]; then
        setup_sdk_environment aarch64
        SYS="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
        MULTIARCH="aarch64-linux-gnu"
        PROC="aarch64"
    else
        setup_sdk_environment arm
        SYS="${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"
        MULTIARCH="arm-linux-gnueabihf"
        PROC="arm"
    fi
    export CFLAGS="${CFLAGS} ${BUILDFLAGS}"
    export CXXFLAGS="${CFLAGS}"
    unset PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
    export PKG_CONFIG_LIBDIR="${SYS}/usr/lib/${MULTIARCH}/pkgconfig:${SYS}/usr/share/pkgconfig:${SYS}/usr/lib/pkgconfig"
    export PKG_CONFIG_SYSROOT_DIR="${SYS}"
}

cmake_base() {
    local source_dir="$1" build_dir="$2"
    shift 2
    cmake -S "${source_dir}" -B "${build_dir}" -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR="${PROC}" \
        -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
        -DPERL_EXECUTABLE=/usr/bin/perl -DGIT_EXECUTABLE=/usr/bin/git \
        -DCMAKE_INSTALL_PREFIX="${SYS}/usr" \
        -DCMAKE_PREFIX_PATH="${SYS}/usr" \
        -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config \
        -DBUILD_SHARED_LIBS=ON -DSDL2_DIR="${ROOT_DIR}/scripts/cmake/SDL2" "$@"
}

# Copy the SONAME lib out of the sysroot into the output dir (device-ready)
deploy_lib() {
    local soname="$1" outdir="$2" prefix="${3:-${SYS}/usr}"
    mkdir -p "${outdir}"
    local library="${prefix}/lib/${soname}"
    if [ ! -f "${library}" ]; then
        library="${prefix}/lib/${MULTIARCH}/${soname}"
    fi
    require_file "${library}" "Satellite library was not installed by its build."
    cp -L "${library}" "${outdir}/${soname}"
    "${STRIP}" "${outdir}/${soname}"
}

stage="$ROOT_DIR/satellite-stage"
SDL2_STAGE="${ROOT_DIR}/satellite-stage/sdl2"

############ 1) SDL3 base into the sysroot (cmake configs for satellites)
install_sdl3_base() {
    local arch="$1"
    env_arch "${arch}"
    if [ -d "${SYS}/usr/lib/cmake/SDL3" ]; then
        echo "=== SDL3 base already installed (${arch}) ==="; return 0
    fi
    echo "=== SDL3 base install (${arch}) ==="
    env_arch "${arch}"
    ( cd "${ROOT_DIR}/SDL3-3.4.10" && rm -rf build && mkdir build && cd build )
    cmake_base "${ROOT_DIR}/SDL3-3.4.10" "${ROOT_DIR}/SDL3-3.4.10/build" \
        -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_UNIX_CONSOLE_BUILD=ON \
        -DSDL_TEST_LIBRARY=OFF -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF \
        -DSDL_ALSA=ON -DSDL_ALSA_SHARED=ON -DSDL_JACK=OFF -DSDL_PIPEWIRE=OFF \
        -DSDL_PULSEAUDIO=ON -DSDL_PULSEAUDIO_SHARED=ON \
        -DSDL_SNDIO=OFF -DSDL_OSS=OFF -DSDL_DISKAUDIO=OFF -DSDL_DUMMYAUDIO=OFF \
        -DSDL_X11=OFF -DSDL_WAYLAND=OFF -DSDL_VULKAN=ON -DSDL_VIVANTE=OFF \
        -DSDL_OPENGL=OFF -DSDL_OPENGLES=ON \
        -DSDL_KMSDRM=ON -DSDL_KMSDRM_SHARED=ON -DSDL_ROCKCHIP=ON \
        -DSDL_HIDAPI=ON -DSDL_HIDAPI_JOYSTICK=ON -DSDL_LIBUDEV=ON -DSDL_DBUS=OFF \
        -DSDL_IBUS=OFF -DSDL_PTHREADS=ON -DSDL_PTHREADS_SEM=ON \
        -DSDL_LIBC=ON -DSDL_GCC_ATOMICS=ON -DSDL_RPATH=OFF \
        -DGBM_LIB="${SYS}/usr/lib/${MULTIARCH}/libgbm.so"
    make -C "${ROOT_DIR}/SDL3-3.4.10/build" -j"$(nproc)"
    make -C "${ROOT_DIR}/SDL3-3.4.10/build" install
}

############ 2) SDL3_ttf 3.2.2 (aarch64 install + arm build)
build_sdl3_ttf() {
    local arch="$1"
    echo "=== SDL3_ttf ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL3_ttf-build-${arch}"
    if [ ! -f "${bdir}/libSDL3_ttf.so.0" ] && [ "${arch}" = "64" ]; then
        # reuse the earlier aarch64 build tree if present
        [ -d "${ROOT_DIR}/SDL3_ttf-build-aarch64" ] && bdir="${ROOT_DIR}/SDL3_ttf-build-aarch64"
    fi
    if [ ! -f "${bdir}/libSDL3_ttf.so.0" ]; then
        cmake_base "${ROOT_DIR}/SDL3_ttf-3.2.2" "${bdir}" \
            -DSDLTTF_VENDORED=OFF -DSDLTTF_HARFBUZZ=OFF \
            -DSDLTTF_BUILD_TESTS=OFF -DSDLTTF_SAMPLES=OFF \
            -DFREETYPE_INCLUDE_DIR_ft2build="${SYS}/usr/include/freetype2" \
            -DFREETYPE_INCLUDE_DIR_freetype2="${SYS}/usr/include/freetype2" \
            -DFREETYPE_LIBRARY="${SYS}/usr/lib/${MULTIARCH}/libfreetype.so"
        make -C "${bdir}" -j"$(nproc)"
    fi
    make -C "${bdir}" install
    deploy_lib "libSDL3_ttf.so.0" "${OUT3}/${arch}"
}

############ 3) SDL3_image 3.4.6
build_sdl3_image() {
    local arch="$1"
    echo "=== SDL3_image ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL3_image-build-${arch}"
    if [ ! -f "${bdir}/libSDL3_image.so.0" ]; then
        cmake_base "${ROOT_DIR}/SDL3_image-3.4.6" "${bdir}" \
            -DSDLIMAGE_VENDORED=ON \
            -DSDLIMAGE_BUILD_TESTS=OFF -DSDLIMAGE_BUILD_SAMPLES=OFF
        make -C "${bdir}" -j"$(nproc)"
    fi
    make -C "${bdir}" install
    deploy_lib "libSDL3_image.so.0" "${OUT3}/${arch}"
}

############ 4) SDL3_mixer 3.2.4
build_sdl3_mixer() {
    local arch="$1"
    echo "=== SDL3_mixer ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL3_mixer-build-${arch}"
    if [ ! -f "${bdir}/libSDL3_mixer.so.0" ]; then
        cmake_base "${ROOT_DIR}/SDL3_mixer-3.2.4" "${bdir}" \
            -DSDLMIXER_VENDORED=ON \
            -DSDLMIXER_BUILD_TESTS=OFF -DSDLMIXER_BUILD_SAMPLES=OFF
        make -C "${bdir}" -j"$(nproc)"
    fi
    make -C "${bdir}" install
    deploy_lib "libSDL3_mixer.so.0" "${OUT3}/${arch}"
}

############ 5) SDL2_ttf 2.24.0
build_sdl2_ttf() {
    local arch="$1"
    echo "=== SDL2_ttf ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL2_ttf-build-${arch}"
    if [ ! -f "${bdir}/libSDL2_ttf-2.0.so.0" ]; then
        cmake_base "${ROOT_DIR}/SDL2_ttf-2.24.0" "${bdir}" \
            -DSDL2TTF_VENDORED=OFF -DSDL2TTF_HARFBUZZ=OFF \
            -DSDL2TTF_BUILD_TESTS=OFF -DSDL2TTF_SAMPLES=OFF \
            -DFREETYPE_INCLUDE_DIR_ft2build="${SYS}/usr/include/freetype2" \
            -DFREETYPE_INCLUDE_DIR_freetype2="${SYS}/usr/include/freetype2" \
            -DFREETYPE_LIBRARY="${SYS}/usr/lib/${MULTIARCH}/libfreetype.so"
        make -C "${bdir}" -j"$(nproc)"
    fi
    # Install into a private prefix: the SDK sysroot's SDL2_ttf headers and
    # library must stay as shipped, or other recipes (EmulationStation) mismatch.
    cmake --install "${bdir}" --prefix "${SDL2_STAGE}/${arch}"
    deploy_lib "libSDL2_ttf-2.0.so.0" "${OUT2}/${arch}" "${SDL2_STAGE}/${arch}"
}

############ 6) SDL2_image 2.8.12
build_sdl2_image() {
    local arch="$1"
    echo "=== SDL2_image ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL2_image-build-${arch}"
    if [ ! -f "${bdir}/libSDL2_image-2.0.so.0" ]; then
        cmake_base "${ROOT_DIR}/SDL2_image-2.8.12" "${bdir}" \
            -DSDL2IMAGE_VENDORED=ON \
            -DSDL2IMAGE_BACKEND_IMAGEIO=OFF -DSDL2IMAGE_BACKEND_WIC=OFF \
            -DSDL2IMAGE_BUILD_TESTS=OFF -DSDL2IMAGE_BUILD_SAMPLES=OFF
        make -C "${bdir}" -j"$(nproc)"
    fi
    # Install into a private prefix: the SDK sysroot's SDL2_image headers and
    # library must stay as shipped, or other recipes (EmulationStation) mismatch.
    cmake --install "${bdir}" --prefix "${SDL2_STAGE}/${arch}"
    deploy_lib "libSDL2_image-2.0.so.0" "${OUT2}/${arch}" "${SDL2_STAGE}/${arch}"
}

############ 7) SDL2_mixer 2.8.2
build_sdl2_mixer() {
    local arch="$1"
    echo "=== SDL2_mixer ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL2_mixer-build-${arch}"
    if [ ! -f "${bdir}/libSDL2_mixer-2.0.so.0" ]; then
        cmake_base "${ROOT_DIR}/SDL2_mixer-2.8.2" "${bdir}" \
            -DSDL2MIXER_VENDORED=ON \
            -DSDL2MIXER_BUILD_TESTS=OFF -DSDL2MIXER_BUILD_SAMPLES=OFF
        make -C "${bdir}" -j"$(nproc)"
    fi
    # Install into a private prefix: the SDK sysroot's SDL2_mixer headers and
    # library must stay as shipped, or other recipes (EmulationStation) mismatch.
    cmake --install "${bdir}" --prefix "${SDL2_STAGE}/${arch}"
    deploy_lib "libSDL2_mixer-2.0.so.0" "${OUT2}/${arch}" "${SDL2_STAGE}/${arch}"
}

############ RUN: 64-bit first, then 32-bit
for arch in 64 32; do
    install_sdl3_base "${arch}"
    build_sdl3_ttf "${arch}"
    build_sdl3_image "${arch}"
    build_sdl3_mixer "${arch}"
    build_sdl2_ttf "${arch}"
    build_sdl2_image "${arch}"
    build_sdl2_mixer "${arch}"
done

echo "=== All satellite builds complete ==="
ls -lh "${OUT2}/64/" "${OUT2}/32/" "${OUT3}/64/" "${OUT3}/32/"
