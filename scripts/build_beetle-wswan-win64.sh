#!/bin/bash
set -e

ROOT_DIR="$1"
CORE_NAME="beetle-wswan-libretro"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
OUTPUT_DIR="${ROOT_DIR}/output/win64"

MINGW_PREFIX="${MINGW_PREFIX:-x86_64-w64-mingw32}"

if ! command -v "${MINGW_PREFIX}-gcc" >/dev/null; then
    echo "${MINGW_PREFIX}-gcc not found; install gcc-mingw-w64-x86-64" >&2
    exit 1
fi

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone https://github.com/lcdyk0517/${CORE_NAME}.git
fi

mkdir -p "${OUTPUT_DIR}"

echo "=== Building Windows x64 (${MINGW_PREFIX}) ==="
cd "${CORE_DIR}"
make clean

make platform=win \
    CC="${MINGW_PREFIX}-gcc" \
    CXX="${MINGW_PREFIX}-g++" \
    AR="${MINGW_PREFIX}-ar" \
    -j"$(nproc)"

"${MINGW_PREFIX}-strip" mednafen_wswan_libretro.dll
mv mednafen_wswan_libretro.dll "${OUTPUT_DIR}/"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/mednafen_wswan_libretro.dll"
