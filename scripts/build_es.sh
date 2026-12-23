#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="EmulationStation-fcamod"
# CORE_NAME="EmulationStation-fcamod-dArkOS-EN"
require_sdk
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output/usr/bin/emulationstation/"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 https://github.com/lcdyk0517/${CORE_NAME}.git
fi

cd "${CORE_DIR}"

# Init submodules
git submodule update --init --recursive 2>&1 | tail -3

# Set environment
setup_sdk_environment aarch64
export SDK_DIR="${SDK_DIR}"
export PKG_CONFIG_PATH="${SDKTARGETSYSROOT}/usr/lib/aarch64-linux-gnu/pkgconfig:${SDKTARGETSYSROOT}/lib/aarch64-linux-gnu/pkgconfig:${SDKTARGETSYSROOT}/usr/lib/pkgconfig:${SDKTARGETSYSROOT}/usr/share/pkgconfig"
export PKG_CONFIG_SYSROOT_DIR="${SDKTARGETSYSROOT}"

# API Keys
ES_KEY_FILE="${ROOT_DIR}/key"
require_file "${ES_KEY_FILE}" "Create ${ES_KEY_FILE} with SCREENSCRAPER_DEV_LOGIN and GAMESDB_APIKEY."
source "${ES_KEY_FILE}"
for ES_KEY_VAR in SCREENSCRAPER_DEV_LOGIN GAMESDB_APIKEY; do
    if [ -z "${!ES_KEY_VAR:-}" ]; then
        echo "Error: ${ES_KEY_VAR} is not set in ${ES_KEY_FILE}" >&2
        exit 1
    fi
done
SCREENSCRAPER_SOFTNAME="ArkOS4CloneEmulationStation"

# Ensure libstdc++.so exists for cmake compiler test
ln -sf libstdc++.so.6 ${SDKTARGETSYSROOT}/usr/lib/aarch64-linux-gnu/libstdc++.so 2>/dev/null || true
ln -sf libstdc++.so.6 ${SDKTARGETSYSROOT}/lib/aarch64-linux-gnu/libstdc++.so 2>/dev/null || true

GCC_LIB_DIR="$(dirname "$("${CXX}" -print-libgcc-file-name)")"
setup_sdk_link_flags "${SDKTARGETSYSROOT}" "${HOST}"
export LDFLAGS="${LDFLAGS} -L${GCC_LIB_DIR} -L${SDKTARGETSYSROOT}/lib/gcc/aarch64-linux-gnu/8 -static-libstdc++ -static-libgcc"

# Build
rm -rf build-aarch64 && mkdir build-aarch64 && cd build-aarch64
# Override CMAKE_TOOLCHAIN_FILE to use our toolchain
export CMAKE_TOOLCHAIN_FILE="${SDK_DIR}/cmake-toolchain.cmake"
RK3326_CPU_FLAGS="-mcpu=cortex-a35 -mtune=cortex-a35 -march=armv8-a+crc+simd+crypto"
cmake \
    -DSCREENSCRAPER_DEV_LOGIN="$SCREENSCRAPER_DEV_LOGIN" \
    -DGAMESDB_APIKEY="$GAMESDB_APIKEY" \
    -DSCREENSCRAPER_SOFTNAME="$SCREENSCRAPER_SOFTNAME" \
    -DCMAKE_TOOLCHAIN_FILE="${SDK_DIR}/cmake-toolchain.cmake" \
    -DCMAKE_SYSROOT="${SDKTARGETSYSROOT}" \
    -DCMAKE_FIND_ROOT_PATH="${SDKTARGETSYSROOT}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_FLAGS_RELEASE="${RK3326_CPU_FLAGS} -O3 -DNDEBUG -pipe -include cmath -include cstring -include cstdio" \
    -DCMAKE_C_FLAGS_RELEASE="${RK3326_CPU_FLAGS} -O3 -DNDEBUG -pipe" \
    -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc -Wl,-O1,--as-needed -L${SDKTARGETSYSROOT}/usr/lib/aarch64-linux-gnu -L${SDKTARGETSYSROOT}/lib/aarch64-linux-gnu -L${GCC_LIB_DIR}" \
    -DCMAKE_SHARED_LINKER_FLAGS="-static-libstdc++ -static-libgcc -Wl,-O1,--as-needed -L${SDKTARGETSYSROOT}/usr/lib/aarch64-linux-gnu -L${SDKTARGETSYSROOT}/lib/aarch64-linux-gnu -L${GCC_LIB_DIR}" \
    -DGLES=ON \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DPKG_CONFIG_EXECUTABLE="${PKG_CONFIG}" \
    ..

make -j$(nproc)

# Strip
${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-strip --strip-debug ../emulationstation

# Fix RPATH
patchelf --set-rpath '/usr/local/lib/aarch64-linux-gnu:/lib/aarch64-linux-gnu:/usr/lib/aarch64-linux-gnu' ../emulationstation 2>/dev/null || true

# Copy config files
mkdir -p "${OUTPUT_DIR}"
cp ../emulationstation "${OUTPUT_DIR}" 2>/dev/null || true
cp -r ../resources "${OUTPUT_DIR}" 2>/dev/null || true


echo "=== Done ==="
ls -lh "${OUTPUT_DIR}"
