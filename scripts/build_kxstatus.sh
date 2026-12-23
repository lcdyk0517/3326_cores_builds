#!/bin/bash
# kxstatus: the minimal KMS status screen azahar-dec.sh shows while it
# decrypts/installs (the framebuffer console is not visible once ES has
# yielded the DRM master). Source: scripts/azahar-defaults/kxstatus.c.
#
# Builds against the 3326 SDK (glibc 2.28 + its libdrm); it only needs
# libdrm.so.2 at run time, which every dArkOS image has.
set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
SDK="${SDK_DIR:-${ROOT_DIR}/rk3326-sdk-proper}"
OUT="${ROOT_DIR}/output/usr/local/bin"
CC="${SDK}/gcc-aarch64/bin/aarch64-linux-gnu-gcc"
INC="${SDK}/gcc-aarch64/aarch64-linux-gnu/libc/usr/include"
LIB="${SDK}/gcc-aarch64/aarch64-linux-gnu/libc/usr/lib/aarch64-linux-gnu"

[ -x "${CC}" ] || { echo "Missing ${CC}" >&2; exit 1; }

mkdir -p "${OUT}"
"${CC}" -O2 -Wall -o "${OUT}/kxstatus" \
	"${SCRIPT_DIR}/azahar-defaults/kxstatus.c" \
	-I"${INC}" -I"${INC}/libdrm" -L"${LIB}" -ldrm
strip --strip-unneeded "${OUT}/kxstatus"
echo "kxstatus built in ${OUT}"
