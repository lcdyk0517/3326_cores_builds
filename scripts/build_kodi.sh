#!/bin/bash
# Kodi 21.3 (GBM/GLES) for RK3326, as shipped in the dArkOS 3326 layer.
#
# Source: xbmc/xbmc at the commit the 3326 tree was built from (21.3 era,
# f8815ee) plus patch/xbmc.patch: rkmpp video decoding in the internal ffmpeg,
# the RGA2 rotation present path in WinSystemGbm*, and the small build fixes
# (TexturePacker, deps Makefiles) needed with the 3326 deps sysroot.
#
# Prerequisite: a Kodi depends sysroot built for this target. The recipe the
# 3326 image used lives in kodi-deps-sysroot (aarch64-none-linux-gnu-release);
# its Toolchain.cmake is handed to CMake below.
set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
PATCH_FILE="${ROOT_DIR}/patch/xbmc.patch"
COMMIT="f8815ee"

SRC="${KODI_SRC:-${ROOT_DIR}/xbmc}"
DEPS="${KODI_DEPS_SYSROOT:-${ROOT_DIR}/kodi-deps-sysroot}"
TOOLCHAIN_FILE="${DEPS}/usr/aarch64-none-linux-gnu-release/share/Toolchain.cmake"
OUT="${ROOT_DIR}/output"

[ -f "${TOOLCHAIN_FILE}" ] || {
	echo "Missing Kodi depends sysroot at ${DEPS}." >&2
	echo "Set KODI_DEPS_SYSROOT to the prefix built by tools/depends." >&2
	exit 1
}

if [ ! -d "${SRC}" ]; then
	git clone https://github.com/xbmc/xbmc "${SRC}"
fi
cd "${SRC}"
git fetch --depth 1 origin "${COMMIT}" 2>/dev/null || true
git checkout -f "${COMMIT}"
git reset --hard HEAD
git clean -fdx -e build-gbm

git apply "${PATCH_FILE}"

CFLAGS="--sysroot=${DEPS} -march=armv8-a+crc -mtune=cortex-a35 -I${DEPS}/usr/include -I${DEPS}/usr/include/aarch64-linux-gnu -fPIC -DPIC -DNDEBUG=1 -Os -isystem ${DEPS}/usr/aarch64-none-linux-gnu-release/include"

cmake -B build-gbm \
	-DCMAKE_TOOLCHAIN_FILE="${TOOLCHAIN_FILE}" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_C_FLAGS="${CFLAGS}" \
	-DCMAKE_CXX_FLAGS="${CFLAGS} -std=c++17" \
	-DCMAKE_INSTALL_PREFIX=/opt/kodi \
	-DCORE_PLATFORM_NAME=gbm \
	-DAPP_RENDER_SYSTEM=gles \
	-DENABLE_EGL=ON \
	-DENABLE_GBM=ON \
	-DENABLE_INTERNAL_FFMPEG=ON \
	-DENABLE_OPTICAL=ON \
	-DENABLE_DVDCSS=ON \
	-DENABLE_AIRTUNES=ON \
	-DENABLE_MICROHTTPD=ON \
	-DENABLE_UPNP=ON \
	-DENABLE_NFS=OFF \
	-DENABLE_MARIADBCLIENT=OFF

cmake --build build-gbm -j"$(nproc)"
DESTDIR="${OUT}" cmake --install build-gbm

# Keep only the runtime pieces: the image ships /opt/kodi, not a toolchain.
rm -rf "${OUT}/opt/kodi/include"

echo "Kodi installed in ${OUT}/opt/kodi"
