#!/bin/bash
set -e

ROOT_DIR="$1"
SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
CORE_DIR="${ROOT_DIR}/scummvm"
OUTPUT_DIR="${ROOT_DIR}/output/opt/scummvm"
PATCH_FILE="${ROOT_DIR}/patch/scummvm.patch"
TAG="v2026.3.0"

# Clone if needed
if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --recursive --depth=1 https://github.com/scummvm/scummvm.git -b ${TAG}
fi

cd "${CORE_DIR}"
git checkout ${TAG} 2>/dev/null || true
git reset --hard HEAD
git clean -fd
git submodule update --init --recursive

# Apply patch
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    git apply "${PATCH_FILE}"
fi

mkdir -p "${OUTPUT_DIR}"

CONFIGURE_OPTS="--backend=sdl --enable-optimizations --opengl-mode=gles2 --enable-vkeybd --disable-debug --enable-release"

for arch in 64 32; do
    echo "=== Building ScummVM ${arch}-bit ==="

    if [[ "${arch}" == "64" ]]; then
        source "${SDK_DIR}/environment-setup" aarch64
        HOST="aarch64-linux-gnu"
    else
        source "${SDK_DIR}/environment-setup" arm
        HOST="arm-linux-gnueabihf"
    fi

    export CC CXX AR RANLIB STRIP PKG_CONFIG
    export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
    export CXXFLAGS="${CFLAGS}"
    export LDFLAGS="${LDFLAGS}"
    export SDL_CFLAGS="$(PKG_CONFIG_SYSROOT_DIR=${SDKTARGETSYSROOT} ${PKG_CONFIG} --cflags sdl2)"
    export SDL_LIBS="$(PKG_CONFIG_SYSROOT_DIR=${SDKTARGETSYSROOT} ${PKG_CONFIG} --libs sdl2)"

    make clean 2>/dev/null || true
    ./configure --host=${HOST} ${CONFIGURE_OPTS}
    make -j$(nproc)

    if [[ "${arch}" == "64" ]]; then
        cp scummvm "${OUTPUT_DIR}/scummvm"
        ${STRIP} "${OUTPUT_DIR}/scummvm"
    else
        cp scummvm "${OUTPUT_DIR}/scummvm32"
        ${STRIP} "${OUTPUT_DIR}/scummvm32"
    fi

    echo "=== Done: ${arch}-bit ==="
done

# Copy extras
mkdir -p "${OUTPUT_DIR}/extra" "${OUTPUT_DIR}/extra/shaders" "${OUTPUT_DIR}/themes"
cp backends/vkeybd/packs/*.zip "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp dists/pred.dic "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp dists/engine-data/*.dat "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp dists/engine-data/grim-patch.lab "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp dists/engine-data/monkey4-patch.m4b "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp dists/engine-data/queen.tbl "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp dists/engine-data/sky.cpt "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp dists/engine-data/wintermute.zip "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp dists/engine-data/xeen.ccs "${OUTPUT_DIR}/extra/" 2>/dev/null || true
cp engines/myst3/shaders/* "${OUTPUT_DIR}/extra/shaders/" 2>/dev/null || true
cp engines/wintermute/base/gfx/opengl/shaders/* "${OUTPUT_DIR}/extra/shaders/" 2>/dev/null || true
cp engines/grim/shaders/* "${OUTPUT_DIR}/extra/shaders/" 2>/dev/null || true
cp engines/stark/shaders/* "${OUTPUT_DIR}/extra/shaders/" 2>/dev/null || true
cp gui/themes/*.zip "${OUTPUT_DIR}/themes/" 2>/dev/null || true
cp gui/themes/translations.dat "${OUTPUT_DIR}/themes/" 2>/dev/null || true
cp gui/themes/shaders.dat "${OUTPUT_DIR}/themes/" 2>/dev/null || true

echo "=== All ScummVM builds complete ==="
ls -lh "${OUTPUT_DIR}/scummvm"*
