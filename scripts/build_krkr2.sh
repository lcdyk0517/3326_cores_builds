#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/KrKr2-Next"

KRKR2_REPO_URL="${KRKR2_REPO_URL:-https://github.com/lcdyk0517/KrKr2-Next.git}"
if [ ! -d "${CORE_DIR}" ] && ! GIT_TERMINAL_PROMPT=0 git ls-remote "${KRKR2_REPO_URL}" HEAD >/dev/null 2>&1; then
    echo "Error: KrKr2 repository unavailable: ${KRKR2_REPO_URL}" >&2
    echo "Set KRKR2_REPO_URL to an accessible mirror containing the pinned commit." >&2
    exit 1
fi

OUTPUT_DIR="${ROOT_DIR}/output/opt/krkr2"
# Check dependencies
DEPS_DIR="${ROOT_DIR}/krkr2-deps/install"
if [ ! -f "${DEPS_DIR}/.build-complete" ]; then
    echo "Dependencies not found at ${DEPS_DIR}"
    echo "Building dependencies first..."
    "${ROOT_DIR}/scripts/build_krkr2_deps.sh" "${ROOT_DIR}"
fi
PATCH_FILE="${ROOT_DIR}/patch/krkr2.patch"
KRKR_COMMIT="3771a119ea5a3214a8c2bed2edf92bf483430efc"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

# Clone if needed
if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 "${KRKR2_REPO_URL}" "${CORE_DIR}"
    cd "${CORE_DIR}"
    git fetch --depth 1 origin ${KRKR_COMMIT}
    git checkout FETCH_HEAD
fi

cd "${CORE_DIR}"
git checkout ${KRKR_COMMIT} 2>/dev/null || true
git reset --hard HEAD
git clean -fd

# Apply patch
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    git apply "${PATCH_FILE}"
fi

setup_sdk_environment aarch64
export CFLAGS="${CFLAGS} -O2 -march=armv8-a+crc -mtune=cortex-a35 -fomit-frame-pointer"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="${LDFLAGS} -L${DEPS_DIR}/lib"
export PKG_CONFIG_PATH="${DEPS_DIR}/lib/pkgconfig"

rm -rf build && mkdir build && cd build
cmake .. \
    -DCMAKE_TOOLCHAIN_FILE=${CORE_DIR}/cmake/toolchains/arkos-rk3326-aarch64.cmake \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=Linux \
    -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
    -DCMAKE_PREFIX_PATH="${DEPS_DIR}" \
    -DOpenCV_DIR=${DEPS_DIR}/lib/cmake/opencv4 \
    -DOpenCV_ROOT=${DEPS_DIR} \
    -DJPEG_INCLUDE_DIR=${DEPS_DIR}/include \
    -DJPEG_LIBRARY=${DEPS_DIR}/lib/libjpeg.so \
    -DBOOST_ROOT=${SYSROOT}/usr \
    -DENABLE_MOVIE=ON \
    -DENABLE_TESTS=OFF \
    -DBUILD_TOOLS=OFF \
    -DBUILD_ENGINE_API=ON

# make -j$(nproc)
make -j2

# Copy binary
mkdir -p "${OUTPUT_DIR}/bin"
cp krkr2 "${OUTPUT_DIR}/bin/"
${STRIP} "${OUTPUT_DIR}/bin/krkr2"

# Copy runtime libraries as actual files with correct SONAME names
mkdir -p "${OUTPUT_DIR}/lib"

cp ${DEPS_DIR}/lib/libopencv_core.so.4.7.0 "${OUTPUT_DIR}/lib/libopencv_core.so.407"
cp ${DEPS_DIR}/lib/libopencv_imgproc.so.4.7.0 "${OUTPUT_DIR}/lib/libopencv_imgproc.so.407"
cp ${DEPS_DIR}/lib/libtinyxml2.so.11.0.0 "${OUTPUT_DIR}/lib/libtinyxml2.so.11"
cp ${DEPS_DIR}/lib/libonig.so.5.5.0 "${OUTPUT_DIR}/lib/libonig.so.5"
cp ${DEPS_DIR}/lib/libturbojpeg.so.0.5.0 "${OUTPUT_DIR}/lib/libturbojpeg.so.0"
cp ${DEPS_DIR}/lib/libunrar.so "${OUTPUT_DIR}/lib/libunrar.so"
cp ${DEPS_DIR}/lib/libwebp.so "${OUTPUT_DIR}/lib/libwebp.so.6"
cp ${DEPS_DIR}/lib/libwebpdemux.so "${OUTPUT_DIR}/lib/libwebpdemux.so.2"
cp ${DEPS_DIR}/lib/libsharpyuv.so.0.0.0 "${OUTPUT_DIR}/lib/libsharpyuv.so.0" 2>/dev/null

# From sysroot
cp ${SYSROOT}/usr/lib/aarch64-linux-gnu/lib7zip.so "${OUTPUT_DIR}/lib/lib7zip.so"
cp ${SYSROOT}/usr/lib/aarch64-linux-gnu/libfmt.so.7.1.3 "${OUTPUT_DIR}/lib/libfmt.so.7"

echo "=== KrKr2-Next build complete ==="
ls -lh "${OUTPUT_DIR}/bin/krkr2"
echo "--- Libraries ---"
ls -lh "${OUTPUT_DIR}/lib/"
