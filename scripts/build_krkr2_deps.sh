#!/bin/bash
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
DEPS_DIR="${ROOT_DIR}/krkr2-deps"
OUTPUT_DIR="${DEPS_DIR}/install"

mkdir -p "${DEPS_DIR}" "${OUTPUT_DIR}"

build_libjpeg_turbo() {
    echo "=== Building libjpeg-turbo ==="
    cd "${DEPS_DIR}"
    if [ ! -d "libjpeg-turbo" ]; then
        git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/libjpeg-turbo/libjpeg-turbo.git
    fi
    cd libjpeg-turbo
    git checkout -- . && git clean -fd

    source "${SDK_DIR}/environment-setup" aarch64
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35"
    export CXXFLAGS="${CFLAGS}"

    rm -rf build && mkdir build && cd build
    cmake .. \
        -DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
        -DCMAKE_INSTALL_PREFIX=${OUTPUT_DIR} \
        -DENABLE_SHARED=ON \
        -DENABLE_STATIC=OFF \
        -DWITH_TURBOJPEG=ON

    make -j$(nproc)
    make install

    echo "=== libjpeg-turbo done ==="
}

build_libwebp() {
    echo "=== Building libwebp ==="
    cd "${DEPS_DIR}"
    if [ ! -d "libwebp" ]; then
        git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/webmproject/libwebp.git
    fi
    cd libwebp
    git checkout -- . && git clean -fd

    source "${SDK_DIR}/environment-setup" aarch64
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35"
    export CXXFLAGS="${CFLAGS}"

    rm -rf build && mkdir build && cd build
    cmake .. \
        -DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
        -DCMAKE_INSTALL_PREFIX=${OUTPUT_DIR} \
        -DWEBP_BUILD_ANIM_UTILS=OFF \
        -DWEBP_BUILD_CWEBP=OFF \
        -DWEBP_BUILD_DWEBP=OFF \
        -DWEBP_BUILD_GIF2WEBP=OFF \
        -DWEBP_BUILD_IMG2WEBP=OFF \
        -DWEBP_BUILD_VWEBP=OFF \
        -DWEBP_BUILD_WEBPINFO=OFF \
        -DWEBP_BUILD_EXTRAS=OFF

    make -j$(nproc)
    make install

    echo "=== libwebp done ==="
}

build_oniguruma() {
    echo "=== Building oniguruma ==="
    cd "${DEPS_DIR}"
    if [ ! -d "oniguruma" ]; then
        git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/kkos/oniguruma.git
    fi
    cd oniguruma
    git checkout -- . && git clean -fd

    source "${SDK_DIR}/environment-setup" aarch64
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35"
    export CXXFLAGS="${CFLAGS}"

    rm -rf build && mkdir build && cd build
    cmake .. \
        -DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
        -DCMAKE_INSTALL_PREFIX=${OUTPUT_DIR} \
        -DBUILD_SHARED_LIBS=ON

    make -j$(nproc)
    make install

    echo "=== oniguruma done ==="
}

build_tinyxml2() {
    echo "=== Building tinyxml2 ==="
    cd "${DEPS_DIR}"
    if [ ! -d "tinyxml2" ]; then
        git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/leethomason/tinyxml2.git
    fi
    cd tinyxml2
    git checkout -- . && git clean -fd

    source "${SDK_DIR}/environment-setup" aarch64
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35"
    export CXXFLAGS="${CFLAGS}"

    rm -rf build && mkdir build && cd build
    cmake .. \
        -DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
        -DCMAKE_INSTALL_PREFIX=${OUTPUT_DIR} \
        -DBUILD_SHARED_LIBS=ON

    make -j$(nproc)
    make install

    echo "=== tinyxml2 done ==="
}

build_unrar() {
    echo "=== Building unrar ==="
    cd "${DEPS_DIR}"
    if [ ! -d "unrar" ]; then
        wget https://www.rarlab.com/rar/unrarsrc-6.2.12.tar.gz
        tar xzf unrarsrc-6.2.12.tar.gz
        rm unrarsrc-6.2.12.tar.gz
    fi
    cd unrar
    make clean 2>/dev/null || true

    source "${SDK_DIR}/environment-setup" aarch64
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fPIC"
    export CXXFLAGS="${CFLAGS} -fPIC"

    # Build shared library
    make -f makefile CXX=${CXX} CXXFLAGS="${CXXFLAGS}" LIBFLAGS="-fPIC" AR=${AR} STRIP=${STRIP} lib
    cp libunrar.so ${OUTPUT_DIR}/lib/
    ln -sf libunrar.so ${OUTPUT_DIR}/lib/libunrar.so.1

    echo "=== unrar done ==="
}

build_opencv() {
    echo "=== Building opencv ==="
    cd "${DEPS_DIR}"
    if [ ! -d "opencv" ]; then
        git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 --branch 4.7.0 https://github.com/opencv/opencv.git
    fi
    cd opencv
    git checkout -- . && git clean -fd

    source "${SDK_DIR}/environment-setup" aarch64
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35"
    export CXXFLAGS="${CFLAGS}"

    rm -rf build && mkdir build && cd build
    cmake .. \
        -DCMAKE_TOOLCHAIN_FILE=${SDK_DIR}/cmake-toolchain.cmake \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_SYSTEM_NAME=Linux \
        -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
        -DCMAKE_INSTALL_PREFIX=${OUTPUT_DIR} \
        -DBUILD_SHARED_LIBS=ON \
        -DBUILD_opencv_core=ON \
        -DBUILD_opencv_imgproc=ON \
        -DBUILD_opencv_highgui=OFF \
        -DBUILD_opencv_video=OFF \
        -DBUILD_opencv_videoio=OFF \
        -DBUILD_opencv_calib3d=OFF \
        -DBUILD_opencv_features2d=OFF \
        -DBUILD_opencv_flann=OFF \
        -DBUILD_opencv_ml=OFF \
        -DBUILD_opencv_objdetect=OFF \
        -DBUILD_opencv_photo=OFF \
        -DBUILD_opencv_stitching=OFF \
        -DBUILD_opencv_python3=OFF \
        -DBUILD_opencv_java=OFF \
        -DBUILD_opencv_apps=OFF \
        -DBUILD_TESTS=OFF \
        -DBUILD_PERF_TESTS=OFF \
        -DBUILD_EXAMPLES=OFF \
        -DWITH_GTK=OFF \
        -DWITH_QT=OFF \
        -DWITH_V4L=OFF \
        -DWITH_FFMPEG=OFF \
        -DWITH_GSTREAMER=OFF \
        -DWITH_OPENCL=OFF \
        -DWITH_TIFF=OFF \
        -DBUILD_opencv_imgcodecs=OFF \
        -DCMAKE_EXE_LINKER_FLAGS="-ldl" \
        -DCMAKE_SHARED_LINKER_FLAGS="-ldl"

    make -j$(nproc)
    make install

    echo "=== opencv done ==="
}

# Build all
build_libjpeg_turbo
build_libwebp
build_oniguruma
build_tinyxml2
build_unrar
build_opencv

# Create cmake configs for all dependencies
echo "=== Creating cmake configs ==="
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

mkdir -p ${OUTPUT_DIR}/lib/cmake/{unrar,uchardet,7zip,OpenAL,Opus,OpusFile,SDL2,Vorbis,WebP,hwy,libjpeg-turbo,lz4,oniguruma,opencv4,tinyxml2,unofficial-angle,unofficial-minizip,zstd,Boost,JXR,fmt,spdlog,libgdiplus}

# unrar
cat > ${OUTPUT_DIR}/lib/cmake/unrar/unrarConfig.cmake << EOF
if(NOT TARGET unrar::unrar)
    add_library(unrar::unrar SHARED IMPORTED)
    set_target_properties(unrar::unrar PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libunrar.so")
endif()
EOF

# uchardet
cat > ${OUTPUT_DIR}/lib/cmake/uchardet/uchardetConfig.cmake << EOF
if(NOT TARGET uchardet::libuchardet)
    add_library(uchardet::libuchardet SHARED IMPORTED)
    set_target_properties(uchardet::libuchardet PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libuchardet.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include/uchardet")
endif()
EOF

# 7zip
cat > ${OUTPUT_DIR}/lib/cmake/7zip/7zipConfig.cmake << EOF
if(NOT TARGET 7zip::7zip)
    add_library(7zip::7zip SHARED IMPORTED)
    set_target_properties(7zip::7zip PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/lib7zip.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include/7zip/CPP;${SYSROOT}/usr/include/7zip/C")
endif()
EOF

# OpenAL
cat > ${OUTPUT_DIR}/lib/cmake/OpenAL/OpenALConfig.cmake << EOF
if(NOT TARGET OpenAL::OpenAL)
    add_library(OpenAL::OpenAL SHARED IMPORTED)
    set_target_properties(OpenAL::OpenAL PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libopenal.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include/AL")
endif()
EOF

# Opus
cat > ${OUTPUT_DIR}/lib/cmake/Opus/OpusConfig.cmake << EOF
if(NOT TARGET Opus::opus)
    add_library(Opus::opus SHARED IMPORTED)
    set_target_properties(Opus::opus PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libopus.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include/opus")
endif()
EOF

# OpusFile
cat > ${OUTPUT_DIR}/lib/cmake/OpusFile/OpusFileConfig.cmake << EOF
if(NOT TARGET OpusFile::opusfile)
    add_library(OpusFile::opusfile SHARED IMPORTED)
    set_target_properties(OpusFile::opusfile PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libopusfile.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
EOF

# SDL2
cat > ${OUTPUT_DIR}/lib/cmake/SDL2/SDL2Config.cmake << EOF
if(NOT TARGET SDL2::SDL2)
    add_library(SDL2::SDL2 SHARED IMPORTED)
    set_target_properties(SDL2::SDL2 PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libSDL2.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include/SDL2")
endif()
EOF

# Vorbis
cat > ${OUTPUT_DIR}/lib/cmake/Vorbis/VorbisConfig.cmake << EOF
if(NOT TARGET Vorbis::vorbis)
    add_library(Vorbis::vorbis SHARED IMPORTED)
    set_target_properties(Vorbis::vorbis PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libvorbis.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
if(NOT TARGET Vorbis::vorbisfile)
    add_library(Vorbis::vorbisfile SHARED IMPORTED)
    set_target_properties(Vorbis::vorbisfile PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libvorbisfile.so")
endif()
if(NOT TARGET Vorbis::vorbisenc)
    add_library(Vorbis::vorbisenc SHARED IMPORTED)
    set_target_properties(Vorbis::vorbisenc PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libvorbisenc.so")
endif()
EOF

# WebP
cat > ${OUTPUT_DIR}/lib/cmake/WebP/WebPConfig.cmake << EOF
if(NOT TARGET WebP::webp)
    add_library(WebP::webp SHARED IMPORTED)
    set_target_properties(WebP::webp PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libwebp.so")
endif()
if(NOT TARGET WebP::webpdecoder)
    add_library(WebP::webpdecoder SHARED IMPORTED)
    set_target_properties(WebP::webpdecoder PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libwebp.so")
endif()
if(NOT TARGET WebP::webpdemux)
    add_library(WebP::webpdemux SHARED IMPORTED)
    set_target_properties(WebP::webpdemux PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libwebpdemux.so")
endif()
EOF

# hwy
cat > ${OUTPUT_DIR}/lib/cmake/hwy/hwyConfig.cmake << EOF
if(NOT TARGET hwy::hwy)
    add_library(hwy::hwy INTERFACE IMPORTED)
    set_target_properties(hwy::hwy PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
EOF

# libjpeg-turbo
cat > ${OUTPUT_DIR}/lib/cmake/libjpeg-turbo/libjpeg-turboConfig.cmake << EOF
if(NOT TARGET libjpeg-turbo::turbojpeg)
    add_library(libjpeg-turbo::turbojpeg SHARED IMPORTED)
    set_target_properties(libjpeg-turbo::turbojpeg PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libturbojpeg.so" INTERFACE_INCLUDE_DIRECTORIES "${OUTPUT_DIR}/include")
endif()
if(NOT TARGET libjpeg-turbo::jpeg)
    add_library(libjpeg-turbo::jpeg SHARED IMPORTED)
    set_target_properties(libjpeg-turbo::jpeg PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libjpeg.so.8" INTERFACE_INCLUDE_DIRECTORIES "${OUTPUT_DIR}/include")
endif()
EOF

# lz4
cat > ${OUTPUT_DIR}/lib/cmake/lz4/lz4Config.cmake << EOF
if(NOT TARGET lz4::lz4)
    add_library(lz4::lz4 SHARED IMPORTED)
    set_target_properties(lz4::lz4 PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/liblz4.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
EOF

# oniguruma
cat > ${OUTPUT_DIR}/lib/cmake/oniguruma/onigurumaConfig.cmake << EOF
if(NOT TARGET oniguruma::oniguruma)
    add_library(oniguruma::oniguruma SHARED IMPORTED)
    set_target_properties(oniguruma::oniguruma PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libonig.so.5.5.0" INTERFACE_INCLUDE_DIRECTORIES "${OUTPUT_DIR}/include")
endif()
if(NOT TARGET oniguruma::onig)
    add_library(oniguruma::onig ALIAS oniguruma::oniguruma)
endif()
EOF

# opencv4
cat > ${OUTPUT_DIR}/lib/cmake/opencv4/OpenCVConfig.cmake << EOF
set(OpenCV_VERSION "4.7.0")
set(OpenCV_LIBS opencv_core opencv_imgproc)
set(OpenCV_INCLUDE_DIRS "${OUTPUT_DIR}/include/opencv4")
set(OpenCV_FOUND TRUE)

if(NOT TARGET opencv_core)
    add_library(opencv_core SHARED IMPORTED)
    set_target_properties(opencv_core PROPERTIES
        IMPORTED_NO_SONAME TRUE
        IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libopencv_core.so.4.7.0"
        INTERFACE_INCLUDE_DIRECTORIES "${OUTPUT_DIR}/include/opencv4"
    )
endif()

if(NOT TARGET opencv_imgproc)
    add_library(opencv_imgproc SHARED IMPORTED)
    set_target_properties(opencv_imgproc PROPERTIES
        IMPORTED_NO_SONAME TRUE
        IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libopencv_imgproc.so.4.7.0"
        INTERFACE_INCLUDE_DIRECTORIES "${OUTPUT_DIR}/include/opencv4"
    )
endif()
EOF

# tinyxml2
cat > ${OUTPUT_DIR}/lib/cmake/tinyxml2/tinyxml2Config.cmake << EOF
if(NOT TARGET tinyxml2::tinyxml2)
    add_library(tinyxml2::tinyxml2 SHARED IMPORTED)
    set_target_properties(tinyxml2::tinyxml2 PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${OUTPUT_DIR}/lib/libtinyxml2.so.11.0.0" INTERFACE_INCLUDE_DIRECTORIES "${OUTPUT_DIR}/include")
endif()
EOF

# unofficial-angle
cat > ${OUTPUT_DIR}/lib/cmake/unofficial-angle/unofficial-angleConfig.cmake << EOF
if(NOT TARGET unofficial::angle::libEGL)
    add_library(unofficial::angle::libEGL SHARED IMPORTED)
    set_target_properties(unofficial::angle::libEGL PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libEGL.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
if(NOT TARGET unofficial::angle::libGLESv2)
    add_library(unofficial::angle::libGLESv2 SHARED IMPORTED)
    set_target_properties(unofficial::angle::libGLESv2 PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libGLESv2.so")
endif()
EOF

# unofficial-minizip
cat > ${OUTPUT_DIR}/lib/cmake/unofficial-minizip/unofficial-minizipConfig.cmake << EOF
if(NOT TARGET unofficial::minizip::minizip)
    add_library(unofficial::minizip::minizip SHARED IMPORTED)
    set_target_properties(unofficial::minizip::minizip PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libminizip.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
EOF

# zstd
cat > ${OUTPUT_DIR}/lib/cmake/zstd/zstdConfig.cmake << EOF
if(NOT TARGET zstd::libzstd)
    add_library(zstd::libzstd SHARED IMPORTED)
    set_target_properties(zstd::libzstd PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libzstd.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
EOF

# Boost
cat > ${OUTPUT_DIR}/lib/cmake/Boost/BoostConfig.cmake << EOF
set(Boost_VERSION "1.67.0")
set(Boost_FOUND TRUE)
set(Boost_LIBRARIES "")
set(_boost_components locale regex iostreams filesystem system thread atomic chrono date_time program_options serialization log log_setup timer)
foreach(_comp \${_boost_components})
    string(TOUPPER \${_comp} _COMP)
    set(Boost_\${_COMP}_FOUND TRUE)
    if(NOT TARGET Boost::\${_comp})
        add_library(Boost::\${_comp} SHARED IMPORTED)
        set_target_properties(Boost::\${_comp} PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libboost_\${_comp}.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
    endif()
    list(APPEND Boost_LIBRARIES Boost::\${_comp})
endforeach()
EOF

# JXR
cat > ${OUTPUT_DIR}/lib/cmake/JXR/JXRConfig.cmake << EOF
if(NOT TARGET JXR::jxr)
    add_library(JXR::jxr SHARED IMPORTED)
    set_target_properties(JXR::jxr PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libjpeg.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
if(NOT TARGET JXR::jxrglue)
    add_library(JXR::jxrglue SHARED IMPORTED)
    set_target_properties(JXR::jxrglue PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libjxrglue.so")
endif()
set(JXR_INCLUDE_DIRS "${SYSROOT}/usr/include")
set(JXR_LIBRARIES JXR::jxr JXR::jxrglue)
EOF

# fmt
cat > ${OUTPUT_DIR}/lib/cmake/fmt/fmtConfig.cmake << EOF
if(NOT TARGET fmt::fmt)
    add_library(fmt::fmt SHARED IMPORTED)
    set_target_properties(fmt::fmt PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libfmt.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
EOF

# spdlog
cat > ${OUTPUT_DIR}/lib/cmake/spdlog/spdlogConfig.cmake << EOF
if(NOT TARGET spdlog::spdlog)
    add_library(spdlog::spdlog SHARED IMPORTED)
    set_target_properties(spdlog::spdlog PROPERTIES IMPORTED_NO_SONAME TRUE IMPORTED_LOCATION "${SYSROOT}/usr/lib/aarch64-linux-gnu/libspdlog.so" INTERFACE_INCLUDE_DIRECTORIES "${SYSROOT}/usr/include")
endif()
EOF

# libgdiplus (stub)
cat > ${OUTPUT_DIR}/lib/cmake/libgdiplus/libgdiplusConfig.cmake << EOF
# libgdiplus not needed on Linux ARM64
EOF

echo "=== All cmake configs created ==="

# Copy WebP shared libraries from sysroot (cmake only builds static)
SYSROOT_WEBP="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc/usr/lib/aarch64-linux-gnu"
cp ${SYSROOT_WEBP}/libwebp.so.6 ${OUTPUT_DIR}/lib/libwebp.so 2>/dev/null
cp ${SYSROOT_WEBP}/libwebpdemux.so.2 ${OUTPUT_DIR}/lib/libwebpdemux.so 2>/dev/null
echo "=== WebP shared libs copied from sysroot ==="

echo "=== All dependencies built ==="
echo "Libraries in ${OUTPUT_DIR}/lib/:"
ls -lh ${OUTPUT_DIR}/lib/*.so* 2>/dev/null
