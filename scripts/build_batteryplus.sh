#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/batteryplus.XXXXXX")"
trap 'rm -rf -- "${BUILD_DIR}"' EXIT
OUTPUT_DIR="${ROOT_DIR}/output/batteryplus"

# Setup cross-compile environment
setup_sdk_environment aarch64

# Create output directory
mkdir -p "${BUILD_DIR}" "${OUTPUT_DIR}"

# Download source
echo "[*] Downloading batteryplus.cpp..."
wget -q --no-check-certificate \
    "https://github.com/Mikhailzrick/knubat.components/raw/refs/heads/main/BatteryPlus/batteryplus.cpp" \
    -O "${BUILD_DIR}/batteryplus.cpp"

# The SDK may contain stale absolute usr/lib/crt*.o symlinks. Point GCC at
# the real multiarch startup objects, independently of those symlinks.
STARTFILE_DIR="${SDKTARGETSYSROOT}/usr/lib/aarch64-linux-gnu"
require_file "${STARTFILE_DIR}/crt1.o" "The SDK must contain the aarch64 C runtime startup objects."

# Cross-compile
echo "[*] Cross-compiling..."
"${CXX}" ${CXXFLAGS} -B"${STARTFILE_DIR}/" -O3 -flto -std=gnu++2a -Wall -Wextra -pedantic \
    "${BUILD_DIR}/batteryplus.cpp" -o "${BUILD_DIR}/batteryplus" ${LDFLAGS} -lstdc++fs

# Strip
"${STRIP}" "${BUILD_DIR}/batteryplus"

# Copy output
cp "${BUILD_DIR}/batteryplus" "${OUTPUT_DIR}/batteryplus"
chmod 755 "${OUTPUT_DIR}/batteryplus"

echo "[+] Done: ${OUTPUT_DIR}/batteryplus"
ls -lh "${OUTPUT_DIR}/batteryplus"
file "${OUTPUT_DIR}/batteryplus"
