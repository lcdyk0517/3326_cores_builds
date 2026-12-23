#!/bin/bash
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
CORE_DIR="${ROOT_DIR}/scummvm"
OUTPUT_DIR="${ROOT_DIR}/output/opt/scummvm"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
SCUMM_LIB="${CORE_DIR}/lib"
DEP_PREFIX="/home/lcdyk/scummvm-deps/aarch64-prefix"

# Clone if needed
if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone https://github.com/scummvm/scummvm.git
fi

cd "${CORE_DIR}"
git fetch --depth 1 origin v2026.4.0 2>/dev/null || true
git checkout -f v2026.4.0 2>/dev/null || true
git reset --hard HEAD -q
git clean -fd -q

# Apply patches
for patch_file in "${ROOT_DIR}"/patch/scummvm*.patch; do
    [ -f "${patch_file}" ] && git apply "${patch_file}" 2>/dev/null || true
done

# Setup toolchain
source "${SDK_DIR}/environment-setup" aarch64 2>/dev/null

# Create lib directory for missing headers/libs
mkdir -p ${SCUMM_LIB}/include ${SCUMM_LIB}/lib

# Copy missing headers from workspace
KRKR2=${ROOT_DIR}/krkr2-deps
NULLI=/home/lcdyk/knulli/knulli-linux
EXTRA=${ROOT_DIR}/extra-mpeg2
OPENBOR=${ROOT_DIR}/openbor-fflns

# JPEG headers
cp ${KRKR2}/install/include/j*.h ${SCUMM_LIB}/include/ 2>/dev/null || true

# MAD headers
cp ${NULLI}/output/a133/build/libmad-0.15.1b/mad.h ${SCUMM_LIB}/include/ 2>/dev/null || true

# Theora headers
mkdir -p ${SCUMM_LIB}/include/theora
cp ${NULLI}/output/a133/build/libtheora-1.1.1/include/theora/*.h ${SCUMM_LIB}/include/theora/ 2>/dev/null || true

# VPX headers
mkdir -p ${SCUMM_LIB}/include/vpx
cp ${OPENBOR}/engine/source/webmlib/vpx/*.h ${SCUMM_LIB}/include/vpx/ 2>/dev/null || true

# FLAC headers
mkdir -p ${SCUMM_LIB}/include/FLAC
cp ${ROOT_DIR}/mame/3rdparty/flac/include/FLAC/*.h ${SCUMM_LIB}/include/FLAC/ 2>/dev/null || true

# MPEG2 headers
mkdir -p ${SCUMM_LIB}/include/mpeg2dec
cp ${EXTRA}/aarch64/usr/include/mpeg2dec/*.h ${SCUMM_LIB}/include/mpeg2dec/ 2>/dev/null || true

# Copy libraries
cp ${NULLI}/output/a133/build/libmad-0.15.1b/.libs/libmad.a ${SCUMM_LIB}/lib/ 2>/dev/null || true
cp ${EXTRA}/aarch64/usr/lib/libmpeg2*.a ${SCUMM_LIB}/lib/ 2>/dev/null || true

# Create library symlinks in sysroot
LIBDIR=${SYSROOT}/usr/lib
AARCH64LIB=${LIBDIR}/aarch64-linux-gnu
for lib in libjpeg libtheoradec libtheoraenc libtheora libvpx libFLAC; do
    [ ! -f ${LIBDIR}/${lib}.so ] && ln -sf aarch64-linux-gnu/${lib}.so ${LIBDIR}/${lib}.so 2>/dev/null
done

# Fix ogg.h extern C
OGG_H=${SYSROOT}/usr/include/ogg/ogg.h
if ! grep -q 'extern "C"' ${OGG_H} 2>/dev/null; then
    sed -i '1i\
#ifdef __cplusplus\
extern "C" {\
#endif' ${OGG_H}
    echo "" >> ${OGG_H}
    echo "#ifdef __cplusplus" >> ${OGG_H}
    echo "}" >> ${OGG_H}
    echo "#endif" >> ${OGG_H}
fi

# Configure
export CXXFLAGS="--sysroot=${SYSROOT} -I${DEP_PREFIX}/include -I${SCUMM_LIB}/include -I${SYSROOT}/usr/include/SDL2 -I${SYSROOT}/usr/include/freetype2 -march=armv8-a+crc -mtune=cortex-a53 -O2 -fPIC"
export CFLAGS="${CXXFLAGS}"
export LDFLAGS="-L${DEP_PREFIX}/lib -lm"
export SDL_CFLAGS="-I${SYSROOT}/usr/include/SDL2 -D_REENTRANT"
export SDL_LIBS="-L${SYSROOT}/usr/lib/aarch64-linux-gnu -lSDL2"

./configure \
    --host=aarch64-linux-gnu \
    --backend=sdl \
    --enable-optimizations \
    --opengl-mode=gles2 \
    --enable-vkeybd \
    --disable-debug \
    --enable-release \
    --enable-all-engines \
    --with-jpeg-prefix=${SCUMM_LIB} \
    --with-mad-prefix=${SCUMM_LIB} \
    --with-flac-prefix=${SCUMM_LIB} \
    --with-mpeg2-prefix=${SCUMM_LIB} \
    --with-vorbis-prefix=${DEP_PREFIX} \
    --with-ogg-prefix=${DEP_PREFIX} \
    --with-gif-prefix=${DEP_PREFIX} \
    --enable-mpcdec \
    --with-mpcdec-prefix=${DEP_PREFIX} \
    --with-theoradec-prefix=${SCUMM_LIB} \
    --with-vpx-prefix=${SCUMM_LIB} \
    --with-png-prefix=${SYSROOT}/usr \
    --with-zlib-prefix=${SYSROOT}/usr \
    --with-freetype2-prefix=${SYSROOT}/usr \
    --with-alsa-prefix=${SYSROOT}/usr

# Fix library order in config.mk (ogg must come after theoradec)
sed -i 's|^LIBS += |LIBS += -Wl,--start-group |' config.mk
sed -i 's|-lfreetype|-lfreetype -Wl,--end-group|' config.mk

# Build
make -j$(nproc)

# Strip and deploy
aarch64-linux-gnu-strip scummvm
mkdir -p "${OUTPUT_DIR}"
cp scummvm "${OUTPUT_DIR}/scummvm"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/scummvm"
