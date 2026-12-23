#!/bin/bash
# hypseus-singe v3.0.2 (SDL3) for RK3326: 64+32 bit cross builds.
# Chain: SDL3 base (sysroot, cmake configs) -> SDL3_ttf/image/mixer
# (sysroot installs, VENDORED codecs from submodules) -> libmpeg2 + libzip
# (extra prefix) -> hypseus itself.
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
HYP_DIR="${ROOT_DIR}/hypseus-singe-3.0.2"
XBASE="${ROOT_DIR}/extra-mpeg2"
OUT="${ROOT_DIR}/output"
BUILDFLAGS="-O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"

HYPSEUS_ARCHS="${HYPSEUS_ARCHS:-64}"
ensure_git_source "${ROOT_DIR}/SDL3-3.4.10" https://github.com/libsdl-org/SDL.git release-3.4.10
ensure_git_source "${ROOT_DIR}/SDL3_ttf-3.2.2" https://github.com/libsdl-org/SDL_ttf.git release-3.2.2
ensure_git_source "${ROOT_DIR}/SDL3_image-3.4.6" https://github.com/libsdl-org/SDL_image.git release-3.4.6 recursive
ensure_git_source "${ROOT_DIR}/SDL3_mixer-3.2.4" https://github.com/libsdl-org/SDL_mixer.git release-3.2.4 recursive
ensure_git_source "${HYP_DIR}" https://github.com/DirtBagXon/hypseus-singe.git v3.0.2 recursive


env_arch() {
    local arch="$1"
    if [ "${arch}" = "64" ]; then
        setup_sdk_environment aarch64
        SYS="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
        MULTIARCH="aarch64-linux-gnu"
        TRIPLET="aarch64-linux-gnu"
        PROC="aarch64"
        XDIR="${XBASE}/aarch64"
    else
        setup_sdk_environment arm
        SYS="${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"
        MULTIARCH="arm-linux-gnueabihf"
        TRIPLET="arm-linux-gnueabihf"
        PROC="arm"
        XDIR="${XBASE}/arm"
    fi
    export CFLAGS="${CFLAGS} ${BUILDFLAGS}"
    export CXXFLAGS="${CFLAGS}"
    unset PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
    export PKG_CONFIG_LIBDIR="${SYS}/usr/lib/${MULTIARCH}/pkgconfig:${SYS}/usr/share/pkgconfig:${SYS}/usr/lib/pkgconfig"
    export PKG_CONFIG_SYSROOT_DIR="${SYS}"
    # vorbis/ogg: SONAME libs and headers exist in the sysroot, but the dev
    # symlinks, the generated ogg/config_types.h and the .pc modules are
    # missing - provide them (hypseus's find_package(Vorbis) needs them).
    if [ ! -e "${SYS}/usr/include/ogg/config_types.h" ]; then
        cat > "${SYS}/usr/include/ogg/config_types.h" <<'EOF'
#ifndef OGG_CONFIG_TYPES_H
#define OGG_CONFIG_TYPES_H
#include <stdint.h>
typedef int16_t ogg_int16_t;
typedef uint16_t ogg_uint16_t;
typedef int32_t ogg_int32_t;
typedef uint32_t ogg_uint32_t;
typedef int64_t ogg_int64_t;
typedef uint64_t ogg_uint64_t;
#endif
EOF
    fi
    for pc in ogg vorbis vorbisenc vorbisfile; do
        case "${pc}" in
            ogg)          libs="-logg" ;;
            vorbis)       libs="-lvorbis" ;;
            vorbisenc)    libs="-lvorbisenc" ;;
            vorbisfile)   libs="-lvorbisfile" ;;
        esac
        if [ ! -f "${SYS}/usr/lib/${MULTIARCH}/pkgconfig/${pc}.pc" ]; then
            cat > "${SYS}/usr/lib/${MULTIARCH}/pkgconfig/${pc}.pc" <<EOF
prefix=/usr
libdir=\${prefix}/lib/${MULTIARCH}
includedir=\${prefix}/include

Name: ${pc}
Description: ${pc} (RK3326 SDK provisioned)
Version: 1.3.7
Libs: -L\${libdir} ${libs}
Cflags: -I\${includedir}
EOF
        fi
    done
    for l in vorbisfile:vorbisfile.so.3 vorbisenc:vorbisenc.so.2 vorbis:vorbis.so.0 ogg:ogg.so.0; do
        [ -e "${SYS}/usr/lib/${MULTIARCH}/lib${l%%:*}.so" ] || \
            ln -sf "lib${l#*:}" "${SYS}/usr/lib/${MULTIARCH}/lib${l%%:*}.so"
    done
}

cmake_base() {
    local source_dir="$1" build_dir="$2"
    shift 2
    cmake -S "${source_dir}" -B "${build_dir}" -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_TOOLCHAIN_FILE="${SDK_DIR}/cmake-toolchain.cmake" \
        -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR="${PROC}" \
        -DCMAKE_INSTALL_PREFIX="${SYS}/usr" \
        -DCMAKE_PREFIX_PATH="${SYS}/usr" \
        -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config \
        -DBUILD_SHARED_LIBS=ON "$@"
}

############ stage 1: SDL3 base into both sysroots (cmake configs)
sdl3_base() {
    local arch="$1"
    env_arch "${arch}"
    if [ -d "${SYS}/usr/lib/cmake/SDL3" ]; then
        echo "=== SDL3 base already installed (${arch}) ==="; return 0
    fi
    echo "=== SDL3 base install (${arch}) ==="
    # The variant builds leave the tree patch-stacked; the base needs pristine
    git -C "${ROOT_DIR}/SDL3-3.4.10" checkout -- . 2>/dev/null || true
    git -C "${ROOT_DIR}/SDL3-3.4.10" clean -fd
    ( cd "${ROOT_DIR}/SDL3-3.4.10" && rm -rf build && mkdir build && cd build )
    cmake_base "${ROOT_DIR}/SDL3-3.4.10" "${ROOT_DIR}/SDL3-3.4.10/build" \
        -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_UNIX_CONSOLE_BUILD=ON \
        -DSDL_TEST_LIBRARY=OFF -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF \
        -DSDL_ALSA=ON -DSDL_ALSA_SHARED=ON -DSDL_JACK=OFF -DSDL_PIPEWIRE=OFF \
        -DSDL_PULSEAUDIO=ON -DSDL_PULSEAUDIO_SHARED=ON \
        -DSDL_SNDIO=OFF -DSDL_OSS=OFF -DSDL_DISKAUDIO=OFF -DSDL_DUMMYAUDIO=OFF \
        -DSDL_X11=OFF -DSDL_WAYLAND=OFF -DSDL_VULKAN=OFF -DSDL_VIVANTE=OFF \
        -DSDL_OPENGL=OFF -DSDL_OPENGLES=ON \
        -DSDL_KMSDRM=ON -DSDL_KMSDRM_SHARED=ON -DSDL_ROCKCHIP=ON \
        -DSDL_HIDAPI=ON -DSDL_HIDAPI_JOYSTICK=ON -DSDL_LIBUDEV=ON -DSDL_DBUS=OFF \
        -DSDL_IBUS=OFF -DSDL_PTHREADS=ON -DSDL_PTHREADS_SEM=ON \
        -DSDL_LIBC=ON -DSDL_GCC_ATOMICS=ON -DSDL_RPATH=OFF \
        -DGBM_LIB="${SYS}/usr/lib/${MULTIARCH}/libgbm.so"
    make -C "${ROOT_DIR}/SDL3-3.4.10/build" -j"$(nproc)"
    make -C "${ROOT_DIR}/SDL3-3.4.10/build" install
}

############ stage 2: SDL3_ttf into sysroot
sdl3_ttf() {
    local arch="$1"
    echo "=== SDL3_ttf ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL3_ttf-build-${arch}"
    if [ ! -f "${bdir}/libSDL3_ttf.so.0.2.2" ]; then
        cmake_base "${ROOT_DIR}/SDL3_ttf-3.2.2" "${bdir}" \
            -DSDLTTF_VENDORED=OFF -DSDLTTF_HARFBUZZ=OFF \
            -DSDLTTF_BUILD_TESTS=OFF -DSDLTTF_SAMPLES=OFF \
            -DFREETYPE_INCLUDE_DIR_ft2build="${SYS}/usr/include/freetype2" \
            -DFREETYPE_INCLUDE_DIR_freetype2="${SYS}/usr/include/freetype2" \
            -DFREETYPE_LIBRARY="${SYS}/usr/lib/${MULTIARCH}/libfreetype.so"
        make -C "${bdir}" -j"$(nproc)"
    fi
    make -C "${bdir}" install
}

############ stage 3: SDL3_image into sysroot
sdl3_image() {
    local arch="$1"
    echo "=== SDL3_image ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL3_image-build-${arch}"
    if [ ! -f "${bdir}/libSDL3_image.so.0.4.6" ]; then
        cmake_base "${ROOT_DIR}/SDL3_image-3.4.6" "${bdir}" \
            -DSDLIMAGE_VENDORED=ON -DSDLIMAGE_AVIF=OFF \
            -DSDLIMAGE_BUILD_TESTS=OFF -DSDLIMAGE_BUILD_SAMPLES=OFF
        make -C "${bdir}" -j"$(nproc)"
    fi
    make -C "${bdir}" install
}

############ stage 4: SDL3_mixer into sysroot
sdl3_mixer() {
    local arch="$1"
    echo "=== SDL3_mixer ${arch} ==="
    env_arch "${arch}"
    local bdir="${ROOT_DIR}/SDL3_mixer-build-${arch}"
    if [ ! -f "${bdir}/libSDL3_mixer.so.0.2.4" ]; then
        cmake_base "${ROOT_DIR}/SDL3_mixer-3.2.4" "${bdir}" \
            -DSDLMIXER_VENDORED=ON \
            -DSDLMIXER_BUILD_TESTS=OFF -DSDLMIXER_BUILD_SAMPLES=OFF
        make -C "${bdir}" -j"$(nproc)"
    fi
    make -C "${bdir}" install
}

############ stage 5: libmpeg2 (mpeg2dec) into the extra prefix
mpeg2() {
    local arch="$1"
    echo "=== libmpeg2 ${arch} ==="
    env_arch "${arch}"
    mkdir -p "${XDIR}/usr/lib/pkgconfig"
    if [ ! -e "${XDIR}/usr/lib/libmpeg2.so" ]; then
        local work="${ROOT_DIR}/mpeg2dec-work-${arch}"
        rm -rf "${work}" && mkdir -p "${work}"
        cd "${work}"
        if [ ! -f "${ROOT_DIR}/mpeg2dec-0.5.1.orig.tar.gz" ]; then
            curl -fL --retry 3 -o mpeg2dec.tar.gz \
                https://deb.debian.org/debian/pool/main/m/mpeg2dec/mpeg2dec_0.5.1.orig.tar.gz || \
                curl -fL --retry 3 -o mpeg2dec.tar.gz \
                https://libmpeg2.sourceforge.net/files/mpeg2dec-0.5.1.tar.gz
        else
            cp "${ROOT_DIR}/mpeg2dec-0.5.1.orig.tar.gz" mpeg2dec.tar.gz
        fi
        tar xzf mpeg2dec.tar.gz
        cd libmpeg2-*
        # 2008-era config.sub/guess (in .auto/) do not know aarch64: refresh
        for f in config.sub config.guess; do
            local found=0 auxdir
            for auxdir in /usr/share/misc "${SYS}/usr/share/misc" "${ROOT_DIR}/SDL3_image-3.4.6/external/libpng"; do
                if [ -f "${auxdir}/${f}" ]; then
                    cp "${auxdir}/${f}" ".auto/${f}"
                    found=1
                    break
                fi
            done
            if [ "${found}" = 0 ]; then
                echo "Error: missing modern ${f}; install autotools-dev." >&2
                exit 1
            fi
        done
        ./configure --host="${TRIPLET}" --prefix="${XDIR}/usr" \
            --disable-sdl --without-x --disable-nls \
            CC="${ROOT_DIR}/scripts/sdk-cc.sh" CXX="${CXX}" CFLAGS="${CFLAGS}" CXXFLAGS="${CXXFLAGS}" LDFLAGS="${LDFLAGS}"
        make -j"$(nproc)"
        make install
        cat > "${XDIR}/usr/lib/pkgconfig/libmpeg2.pc" <<EOF
prefix=${XDIR}/usr
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: libmpeg2
Description: libmpeg2 MPEG-2 decoder (cross-built for RK3326)
Version: 0.5.1
Libs: -L\${libdir} -lmpeg2
Cflags: -I\${includedir}
EOF
    fi
}

############ stage 5b: libzip into the extra prefix
libzip() {
    local arch="$1"
    echo "=== libzip ${arch} ==="
    env_arch "${arch}"
    mkdir -p "${XDIR}/usr/lib/pkgconfig"
    if [ ! -e "${XDIR}/usr/lib/libzip.so" ]; then
        local work="${ROOT_DIR}/libzip-work-${arch}"
        rm -rf "${work}" && mkdir -p "${work}"
        cd "${work}"
        if [ ! -f "${ROOT_DIR}/libzip-1.10.1.tar.gz" ]; then
            curl -fL --retry 3 -o libzip.tar.gz \
                https://github.com/nih-at/libzip/releases/download/v1.10.1/libzip-1.10.1.tar.gz
        else
            cp "${ROOT_DIR}/libzip-1.10.1.tar.gz" libzip.tar.gz
        fi
        tar xzf libzip.tar.gz
        cd libzip-*
        cmake -S . -B build -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_TOOLCHAIN_FILE="${SDK_DIR}/cmake-toolchain.cmake" \
            -DCMAKE_INSTALL_PREFIX="${XDIR}/usr" \
            -DCMAKE_FIND_ROOT_PATH="${SYS}/usr" \
            -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
            -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
            -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
            -DENABLE_OPENSSL=OFF -DENABLE_GNUTLS=OFF -DENABLE_MBEDTLS=OFF \
            -DENABLE_COMMONCRYPTO=OFF -DENABLE_BZIP2=OFF -DENABLE_LZMA=OFF \
            -DENABLE_ZSTD=OFF -DENABLE_WINDOWS_CRYPTO=OFF \
            -DBUILD_TOOLS=OFF -DBUILD_REGRESS=OFF -DBUILD_DOC=OFF \
            -DBUILD_EXAMPLES=OFF
        cmake --build build -j"$(nproc)"
        cmake --install build
    fi
}

############ stage 6: hypseus-singe itself
hypseus() {
    local arch="$1"
    echo "=== hypseus-singe ${arch} ==="
    env_arch "${arch}"
    # SDK host-tool copies lack their data files; use installed host Autotools.
    for tool in /usr/bin/libtoolize /usr/bin/autoreconf /usr/bin/automake; do
        if [ ! -x "${tool}" ]; then
            echo "Error: install autoconf automake libtool autotools-dev on the host." >&2
            exit 1
        fi
    done
    export PATH="/usr/bin:/bin:${PATH}"
    export PKG_CONFIG_PATH="${XDIR}/usr/lib/pkgconfig:${PKG_CONFIG_LIBDIR}"
    local zip_patch="${ROOT_DIR}/patch/hypseus-libzip-target.patch"
    if git -C "${HYP_DIR}" apply --check "${zip_patch}" 2>/dev/null; then
        git -C "${HYP_DIR}" apply "${zip_patch}"
    elif ! git -C "${HYP_DIR}" apply --reverse --check "${zip_patch}" 2>/dev/null; then
        echo "Error: cannot apply Hypseus libzip target fix." >&2
        exit 1
    fi
    local bdir="${HYP_DIR}/build-${arch}"
    if [ ! -f "${bdir}/hypseus" ]; then
        cmake -S "${HYP_DIR}/src" -B "${bdir}" -G "Unix Makefiles" \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR="${PROC}" \
            -DCMAKE_INSTALL_PREFIX="${SYS}/usr" \
            -DCMAKE_PREFIX_PATH="${SYS}/usr" \
            -DCMAKE_FIND_ROOT_PATH="${SYS}/usr;${XDIR}/usr" \
            -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
            -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
            -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
            -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config
        make -C "${bdir}" -j"$(nproc)"
    fi
    "${STRIP}" "${bdir}/hypseus"
    mkdir -p "${OUT}/${arch}"
    cp -p "${bdir}/hypseus" "${OUT}/${arch}/hypseus-singe"
}

############ RUN
for arch in ${HYPSEUS_ARCHS}; do
    sdl3_base "${arch}"
    sdl3_ttf "${arch}"
    sdl3_image "${arch}"
    sdl3_mixer "${arch}"
    mpeg2 "${arch}"
    libzip "${arch}"
    hypseus "${arch}"
done

echo "=== All hypseus-singe builds complete ==="
for arch in ${HYPSEUS_ARCHS}; do
    ls -lh "${OUT}/${arch}/hypseus-singe"
done
