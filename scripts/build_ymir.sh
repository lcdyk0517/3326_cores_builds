#!/bin/bash
# Build Ymir (Sega Saturn emulator, SDL3 frontend) for RK3326 aarch64.
#
# Toolchain: ARM GNU toolchain 14.2 (aarch64-none-linux-gnu) because ymir-core
# needs C++20 and the SDK ships GCC 8.3. The SDK itself is NOT modified.
#
# glibc strategy:
#  - The toolchain's libstdc++ requires GLIBC_2.33/2.34 symbols, so anything
#    that links it cannot target the device's glibc 2.30. Therefore:
#    * C dependencies (zlib/zstd/miniz/openssl/curl/SDL3) build against the
#      SDK's glibc 2.30 sysroot and stay natively runnable on the device.
#    * rtmidi builds with its dummy API (no MIDI needed on a handheld) against
#      the toolchain's own sysroot, as a static archive.
#    * ymir-sdl3 links statically against libstdc++/libgcc and therefore needs
#      glibc >= 2.34 at runtime: it is launched through the glibc-2.42 runtime
#      already deployed on the device (/opt/glibc-2.42), same as mame 0.281.
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
TC_DIR="${ROOT_DIR}/arm-gcc-14.2"
TC_BIN="${TC_DIR}/bin/aarch64-none-linux-gnu"
TC_LIBC="${TC_DIR}/aarch64-none-linux-gnu/libc"
SYS="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
DEP="${ROOT_DIR}/ymir-deps/aarch64"
SRC="${ROOT_DIR}/ymir-deps/src"
SDL3_SRC="${ROOT_DIR}/SDL3-3.4.16"
SDL3_COPY="${ROOT_DIR}/SDL3-ymir"
PATCH_DIR="${ROOT_DIR}/patch/sdl3-patch"
OUT_DIR="${ROOT_DIR}/output/opt/ymir/64"
YMIR_DIR="${ROOT_DIR}/Ymir"
TCFILE_SDK="${ROOT_DIR}/ymir-deps/ymir-aarch64-sdk-sysroot.cmake"
TCFILE_PLAIN="${ROOT_DIR}/ymir-deps/ymir-aarch64-toolchain-sysroot.cmake"
OPT_FLAGS="-O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"

# ---------------------------------------------------------------- toolchain
if [ ! -d "${TC_DIR}/bin" ]; then
    echo "=== Extracting ARM GNU toolchain 14.2 ==="
    mkdir -p "${TC_DIR}"
    tar xJf "${ROOT_DIR}/arm-gnu-toolchain-14.2-x86_64-aarch64.tar.xz" \
        -C "${TC_DIR}" --strip-components=1
fi

# Variant 1: SDK glibc 2.30 sysroot (C deps that must stay device-native)
cat > "${TCFILE_SDK}" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER   "${TC_BIN}-gcc")
set(CMAKE_CXX_COMPILER "${TC_BIN}-g++")
set(CMAKE_ASM_COMPILER "${TC_BIN}-gcc")
set(CMAKE_AR     "${TC_BIN}-ar"     CACHE FILEPATH "" FORCE)
set(CMAKE_RANLIB "${TC_BIN}-ranlib" CACHE FILEPATH "" FORCE)
set(CMAKE_STRIP  "${TC_BIN}-strip"  CACHE FILEPATH "" FORCE)
set(CMAKE_SYSROOT "${SYS}")
set(CMAKE_FIND_ROOT_PATH "${SYS}" "${DEP}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(PKG_CONFIG_EXECUTABLE /usr/bin/pkg-config)
EOF

# Variant 2: the toolchain's own (newer glibc) sysroot, for C++20 consumers
cat > "${TCFILE_PLAIN}" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER   "${TC_BIN}-gcc")
set(CMAKE_CXX_COMPILER "${TC_BIN}-g++")
set(CMAKE_ASM_COMPILER "${TC_BIN}-gcc")
set(CMAKE_AR     "${TC_BIN}-ar"     CACHE FILEPATH "" FORCE)
set(CMAKE_RANLIB "${TC_BIN}-ranlib" CACHE FILEPATH "" FORCE)
set(CMAKE_STRIP  "${TC_BIN}-strip"  CACHE FILEPATH "" FORCE)
set(CMAKE_SYSROOT "${TC_LIBC}")
set(CMAKE_FIND_ROOT_PATH "${TC_LIBC}" "${DEP}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(PKG_CONFIG_EXECUTABLE /usr/bin/pkg-config)
EOF

# Variant 3: host clang 17 with the ARM toolchain's GCC install — upstream's
# aarch64 NEON code relies on clang's implicit vector reinterpretations which
# GCC rejects (30+ errors in vdp_renderer_sw.cpp alone).
TCFILE_CLANG="${ROOT_DIR}/ymir-deps/ymir-aarch64-clang.cmake"
cat > "${TCFILE_CLANG}" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER   /usr/lib/llvm-17/bin/clang)
set(CMAKE_CXX_COMPILER /usr/lib/llvm-17/bin/clang++)
set(CMAKE_ASM_COMPILER /usr/lib/llvm-17/bin/clang)
set(CMAKE_ASM_FLAGS_INIT "--target=aarch64-none-linux-gnu")
set(CMAKE_AR     "${TC_BIN}-ar"     CACHE FILEPATH "" FORCE)
set(CMAKE_RANLIB "${TC_BIN}-ranlib" CACHE FILEPATH "" FORCE)
set(CMAKE_STRIP  "${TC_BIN}-strip"  CACHE FILEPATH "" FORCE)
set(CMAKE_SYSROOT "${TC_LIBC}")
set(CMAKE_FIND_ROOT_PATH "${TC_LIBC}" "${DEP}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(PKG_CONFIG_EXECUTABLE /usr/bin/pkg-config)
EOF

CLANG_FLAGS="--target=aarch64-none-linux-gnu --gcc-toolchain=${TC_DIR} -stdlib=libstdc++"

# pkg-config sees only our dep prefix + the SDK sysroot (never the host /usr).
export PKG_CONFIG_LIBDIR="${DEP}/lib/pkgconfig:${SYS}/usr/lib/aarch64-linux-gnu/pkgconfig:${SYS}/usr/share/pkgconfig:${SYS}/usr/lib/pkgconfig"
export PKG_CONFIG_SYSROOT_DIR="${SYS}"

cmake_run() {  # cmake_run <toolchain-file> <src> <build> [extra...]
    local tc="$1"; shift
    local src="$1"; shift
    local build="$1"; shift
    cmake -S "${src}" -B "${build}" \
        -DCMAKE_TOOLCHAIN_FILE="${tc}" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_FLAGS="${OPT_FLAGS}" \
        -DCMAKE_CXX_FLAGS="${OPT_FLAGS}" \
        -DCMAKE_INSTALL_PREFIX="${DEP}" \
        -DCMAKE_PREFIX_PATH="${DEP}" \
        "$@"
}

# ---------------------------------------------------------------- zlib (static, SDK sysroot)
if [ ! -f "${DEP}/lib/libz.a" ]; then
    echo "=== Building zlib 1.3.1 (static) ==="
    rm -rf "${SRC}/zlib-1.3.1" "${SRC}/zlib-build"
    tar xzf "${SRC}/zlib-1.3.1.tar.gz" -C "${SRC}"
    cmake_run "${TCFILE_SDK}" "${SRC}/zlib-1.3.1" "${SRC}/zlib-build" -DBUILD_SHARED_LIBS=OFF
    cmake --build "${SRC}/zlib-build" -j$(nproc) > /dev/null
    cmake --install "${SRC}/zlib-build" > /dev/null
    echo "=== zlib done ==="
fi

# ---------------------------------------------------------------- zstd (static, toolchain sysroot)
# zstd's CMake unconditionally enables CXX, whose try-compile cannot link
# against the SDK's glibc 2.30 (toolchain libstdc++ needs 2.34+). Static C
# library compiled against the newer sysroot is fine: the final app needs
# glibc 2.42 at runtime regardless.
if [ ! -f "${DEP}/lib/libzstd.a" ]; then
    echo "=== Building zstd 1.5.7 (static) ==="
    rm -rf "${SRC}/zstd-1.5.7" "${SRC}/zstd-build"
    tar xzf "${SRC}/zstd-1.5.7.tar.gz" -C "${SRC}"
    cmake_run "${TCFILE_PLAIN}" "${SRC}/zstd-1.5.7/build/cmake" "${SRC}/zstd-build" \
        -DZSTD_BUILD_SHARED=OFF -DZSTD_BUILD_STATIC=ON \
        -DZSTD_BUILD_PROGRAMS=OFF -DZSTD_BUILD_TESTS=OFF \
        -DZSTD_LEGACY_SUPPORT=OFF
    cmake --build "${SRC}/zstd-build" -j$(nproc) > /dev/null
    cmake --install "${SRC}/zstd-build" > /dev/null
    echo "=== zstd done ==="
fi

# ---------------------------------------------------------------- miniz (static, SDK sysroot)
if [ ! -f "${DEP}/lib/libminiz.a" ]; then
    echo "=== Building miniz 3.0.2 (static) ==="
    rm -rf "${SRC}/miniz-3.0.2" "${SRC}/miniz-build"
    tar xzf "${SRC}/miniz-3.0.2.tar.gz" -C "${SRC}"
    cmake_run "${TCFILE_SDK}" "${SRC}/miniz-3.0.2" "${SRC}/miniz-build" \
        -DBUILD_SHARED_LIBS=OFF
    cmake --build "${SRC}/miniz-build" -j$(nproc) > /dev/null
    cmake --install "${SRC}/miniz-build" > /dev/null
    echo "=== miniz done ==="
fi

# ---------------------------------------------------------------- OpenSSL (static, SDK sysroot)
if [ ! -f "${DEP}/lib/libssl.a" ]; then
    echo "=== Building OpenSSL 3.5.4 (static) ==="
    rm -rf "${SRC}/openssl-3.5.4"
    tar xzf "${SRC}/openssl-3.5.4.tar.gz" -C "${SRC}"
    (cd "${SRC}/openssl-3.5.4" && \
        CC="${TC_BIN}-gcc --sysroot=${SYS}" AR="${TC_BIN}-ar" \
        ./Configure linux-aarch64 \
            --prefix="${DEP}" --openssldir="${DEP}/ssl" \
            no-shared no-tests no-docs no-legacy \
        && make -j$(nproc) > /dev/null \
        && make install_sw > /dev/null \
        && { [ -e "${DEP}/lib/cmake/OpenSSL"* ] || make install_dev > /dev/null; })
    echo "=== OpenSSL done ==="
fi

# ---------------------------------------------------------------- curl (static, SDK sysroot)
if [ ! -f "${DEP}/lib/libcurl.a" ]; then
    echo "=== Building curl 8.16.0 (static) ==="
    rm -rf "${SRC}/curl-8.16.0" "${SRC}/curl-build"
    tar xJf "${SRC}/curl-8.16.0.tar.xz" -C "${SRC}"
    cmake_run "${TCFILE_SDK}" "${SRC}/curl-8.16.0" "${SRC}/curl-build" \
        -DBUILD_SHARED_LIBS=OFF -DBUILD_STATIC_LIBS=ON \
        -DBUILD_CURL_EXE=OFF -DBUILD_TESTING=OFF \
        -DBUILD_LIBCURL_DOCS=OFF -DENABLE_CURL_MANUAL=OFF \
        -DCURL_USE_OPENSSL=ON -DCURL_USE_LIBSSH2=OFF \
        -DCURL_USE_LIBPSL=OFF -DCURL_DISABLE_LDAP=ON -DCURL_DISABLE_LDAPS=ON \
        -DCURL_BROTLI=OFF -DCURL_ZSTD=OFF \
        -DCMAKE_REQUIRED_LIBRARIES="-ldl;-lpthread" \
        -DCURL_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt \
        -DCURL_CA_PATH=/etc/ssl/certs
    cmake --build "${SRC}/curl-build" -j$(nproc) > /dev/null
    cmake --install "${SRC}/curl-build" > /dev/null
    echo "=== curl done ==="
fi

# ---------------------------------------------------------------- rtmidi (static, dummy API, toolchain sysroot)
if [ ! -f "${DEP}/lib/librtmidi.a" ]; then
    echo "=== Building rtmidi 6.0.0 (static, dummy API) ==="
    rm -rf "${SRC}/rtmidi-6.0.0" "${SRC}/rtmidi-build"
    tar xzf "${SRC}/rtmidi-6.0.0.tar.gz" -C "${SRC}"
    cmake_run "${TCFILE_PLAIN}" "${SRC}/rtmidi-6.0.0" "${SRC}/rtmidi-build" \
        -DBUILD_SHARED_LIBS=OFF -DRTMIDI_API_ALSA=OFF -DRTMIDI_API_JACK=OFF
    cmake --build "${SRC}/rtmidi-build" -j$(nproc) > /dev/null
    cmake --install "${SRC}/rtmidi-build" > /dev/null
    echo "=== rtmidi done ==="
fi

# ---------------------------------------------------------------- SDL3 (shared, SDK sysroot)
# Fresh tree copy so build_sdl3.sh's git clean never sees our build dir.
if [ ! -f "${DEP}/lib/libSDL3.so.0.4.16" ]; then
    echo "=== Building SDL3 3.4.16 (shared, for Ymir) ==="
    rm -rf "${SDL3_COPY}"
    cp -r "${SDL3_SRC}" "${SDL3_COPY}"
    cd "${SDL3_COPY}"
    git checkout -- . 2>/dev/null || true
    git clean -fdq
    for p in sdl3-patch-0001-egl.patch sdl3-patch-0002-disable-mouse-cursor.patch; do
        patch -Np1 -s < "${PATCH_DIR}/${p}"
    done

    # GBM dlopen-name hijack (same as build_sdl3.sh)
    mkdir -p "${ROOT_DIR}/sdl3-fakelib"
    gbm_blob="$(readlink -f "${SYS}/usr/lib/aarch64-linux-gnu/libgbm.so")"
    ln -f "${gbm_blob}" "${ROOT_DIR}/sdl3-fakelib/libgbm.so" 2>/dev/null || \
        cp -p "${gbm_blob}" "${ROOT_DIR}/sdl3-fakelib/libgbm.so"

    cmake -S . -B build-ymir \
        -DCMAKE_TOOLCHAIN_FILE="${TCFILE_SDK}" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_FLAGS="${OPT_FLAGS}" \
        -DCMAKE_CXX_FLAGS="${OPT_FLAGS}" \
        -DCMAKE_INSTALL_PREFIX="${DEP}" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_UNIX_CONSOLE_BUILD=ON \
        -DSDL_TEST_LIBRARY=OFF -DSDL_TESTS=OFF -DSDL_INSTALL_TESTS=OFF -DSDL_EXAMPLES=OFF \
        -DSDL_ALSA=ON -DSDL_ALSA_SHARED=ON \
        -DSDL_JACK=OFF -DSDL_PIPEWIRE=OFF \
        -DSDL_PULSEAUDIO=ON -DSDL_PULSEAUDIO_SHARED=ON \
        -DSDL_SNDIO=OFF -DSDL_OSS=OFF -DSDL_DISKAUDIO=OFF -DSDL_DUMMYAUDIO=OFF \
        -DSDL_X11=OFF -DSDL_WAYLAND=OFF -DSDL_VULKAN=OFF -DSDL_VIVANTE=OFF \
        -DSDL_OPENGL=OFF -DSDL_OPENGLES=ON \
        -DSDL_KMSDRM=ON -DSDL_KMSDRM_SHARED=ON -DSDL_ROCKCHIP=ON \
        -DSDL_HIDAPI=ON -DSDL_HIDAPI_JOYSTICK=ON \
        -DSDL_LIBUDEV=ON -DSDL_DBUS=OFF -DSDL_IBUS=OFF \
        -DSDL_PTHREADS=ON -DSDL_PTHREADS_SEM=ON \
        -DSDL_LIBC=ON -DSDL_GCC_ATOMICS=ON \
        -DSDL_RPATH=OFF \
        -DGBM_LIB="${ROOT_DIR}/sdl3-fakelib/libgbm.so" \
        -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config
    cmake --build build-ymir -j$(nproc) > /dev/null
    cmake --install build-ymir > /dev/null
    echo "=== SDL3 done ==="
fi

# ---------------------------------------------------------------- Ymir
if [ ! -f "${YMIR_DIR}/build-ymir/apps/ymir-sdl3/ymir-sdl3" ]; then
    echo "=== Building Ymir + ymir-sdl3 ==="
    cd "${YMIR_DIR}"
    git checkout -- . 2>/dev/null || true
    git clean -fdq
    # Always configure fresh: reusing a cache written by a different toolchain
    # (GCC vs clang) poisons compiler detection and every try_compile.
    rm -rf build-ymir
    cmake -S . -B build-ymir \
        -DCMAKE_TOOLCHAIN_FILE="${TCFILE_CLANG}" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_FLAGS="${CLANG_FLAGS} ${OPT_FLAGS}" \
        -DCMAKE_CXX_FLAGS="-I${DEP}/include ${CLANG_FLAGS} ${OPT_FLAGS}" \
        -DCMAKE_EXE_LINKER_FLAGS="${CLANG_FLAGS} -fuse-ld=lld -static-libstdc++ -static-libgcc -Wl,-rpath,\$ORIGIN -Wl,-rpath-link,${DEP}/lib -Wl,-rpath-link,${SYS}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,${SYS}/lib/aarch64-linux-gnu" \
        -DYmir_ENABLE_SANDBOX=OFF \
        -DYmir_ENABLE_TESTS=OFF \
        -DYmir_ENABLE_YMDASM=OFF \
        -DYmir_ENABLE_IPO=OFF \
        -DYmir_ENABLE_IMGUI_DEMO=OFF \
        -DYmir_DEV_BUILD=OFF
    cmake --build build-ymir -j$(nproc) > "${ROOT_DIR}/ymir-deps/ymir-build.log" 2>&1
    echo "=== Ymir done ==="
fi

# ---------------------------------------------------------------- deploy
echo "=== Deploying ==="
BIN="$(ls "${YMIR_DIR}/build-ymir/apps/ymir-sdl3/ymir-sdl3" 2>/dev/null || true)"
if [ -z "${BIN}" ]; then
    echo "FATAL: ymir-sdl3 binary not found in ${YMIR_DIR}/build-ymir/apps/ymir-sdl3/"
    ls "${YMIR_DIR}/build-ymir/apps/ymir-sdl3/" | head
    exit 1
fi
mkdir -p "${OUT_DIR}"
cp "${BIN}" "${OUT_DIR}/ymir-sdl3"
"${TC_BIN}-strip" "${OUT_DIR}/ymir-sdl3"
cp "${DEP}/lib/libSDL3.so.0.4.16" "${OUT_DIR}/"
"${TC_BIN}-strip" "${OUT_DIR}/libSDL3.so.0.4.16"
ln -sf libSDL3.so.0.4.16 "${OUT_DIR}/libSDL3.so.0"

# Launcher: the app's static libstdc++ needs glibc >= 2.34, so it runs through
# the glibc 2.42 runtime deployed on the device (same mechanism as mame 0.281).
cat > "${OUT_DIR}/ymir.sh" <<'EOF'
#!/bin/bash
# Ymir (SDL3) launcher for dArkOS / glibc 2.30 — runs through glibc 2.42 runtime.
DIR="$(cd "$(dirname "$0")" && pwd)"
LOADER=/opt/glibc-2.42/lib/ld-linux-aarch64.so.1
if [ ! -x "${LOADER}" ]; then
    echo "glibc-2.42 runtime not found at /opt/glibc-2.42" >&2
    exit 1
fi
export LD_LIBRARY_PATH="${DIR}:/opt/glibc-2.42/lib:/lib/aarch64-linux-gnu:/usr/lib/aarch64-linux-gnu"
exec "${LOADER}" --library-path "${LD_LIBRARY_PATH}" "${DIR}/ymir-sdl3" "$@"
EOF
chmod +x "${OUT_DIR}/ymir.sh"

echo "=== All Ymir builds complete ==="
ls -lh "${OUT_DIR}/"
