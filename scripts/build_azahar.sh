#!/bin/bash
# Azahar (Nintendo 3DS) libretro core for RK3326.
#
# The working tree is Azahar tag 2126.2 plus the 3562 dArkOS port already
# present in the tree this was built from (GammaOS azahar-nano changes,
# large-screen layout, GPU switches, shader-cache fixes and, on top of those,
# the simplified-Chinese core options and the hotkey+ABXY layout switching).
# patch/azahar.patch captures the resulting tree.
#
# Toolchain: the 3326 clang cross wrappers ($HOME/sdl2_xbuild). The core is
# built for the trixie ABI (GLIBC 2.38); RetroArch's wrapper starts it through
# /opt/glibc-2.42 on ArkOS 2.30 and natively on dArkOS4Clone.
#
# PGO: set AZAHAR_PROFILE to an azahar.profdata file to build with the profile
# (the shipped core was built with azahar-nano-merged-20261020.profdata.gz).
set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
PATCH_FILE="${ROOT_DIR}/patch/azahar.patch"
TAG="2126.2"

SRC="${AZAHAR_SRC:-${ROOT_DIR}/azahar}"
TOOLCHAIN="${AZAHAR_TOOLCHAIN:-${HOME}/sdl2_xbuild}"
SYSROOT="${AZAHAR_SYSROOT:-${TOOLCHAIN}/sysroot}"
CROSS_GCC="${AZAHAR_CROSS_GCC:-${ROOT_DIR}/cross-gcc14/usr}"
OUT="${ROOT_DIR}/output"

PGO_FLAGS=""
[ -n "${AZAHAR_PROFILE:-}" ] && PGO_FLAGS="-fprofile-use=${AZAHAR_PROFILE} -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date -Wno-backend-plugin"

[ -x "${TOOLCHAIN}/bin/ac-clang" ] || {
	echo "Missing ${TOOLCHAIN}/bin/ac-clang (the 3326 clang cross wrappers)." >&2
	exit 1
}

if [ ! -d "${SRC}" ]; then
	git clone --recursive https://github.com/azahar-emu/azahar.git "${SRC}"
fi
cd "${SRC}"
git fetch --tags --depth 1 origin "${TAG}" 2>/dev/null || true
git checkout -f "${TAG}"
git submodule update --init --recursive --depth 1
git reset --hard HEAD
git clean -fdx -e build-3326

git apply "${PATCH_FILE}"

# The kernel headers the core needs come from the 3326 cross gcc; the trixie
# sysroot the clang wrappers use does not carry linux/ headers on its own.
cmake -G Ninja -B build-3326 \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_C_COMPILER="${TOOLCHAIN}/bin/ac-clang" \
	-DCMAKE_CXX_COMPILER="${TOOLCHAIN}/bin/ac-clang++" \
	-DCMAKE_C_FLAGS="-march=armv8-a -B${CROSS_GCC}/bin -idirafter ${CROSS_GCC}/aarch64-linux-gnu/include ${PGO_FLAGS}" \
	-DCMAKE_CXX_FLAGS="-march=armv8-a -B${CROSS_GCC}/bin -idirafter ${CROSS_GCC}/aarch64-linux-gnu/include -DUSING_GLES ${PGO_FLAGS}" \
	-DENABLE_LIBRETRO=ON \
	-DENABLE_OPENGL=ON \
	-DENABLE_VULKAN=ON \
	-DENABLE_TESTS=OFF \
	-DENABLE_LTO=OFF \
	-DCITRA_WARNINGS_AS_ERRORS=OFF

ninja -C build-3326 -j"$(nproc)" citra_libretro

mkdir -p "${OUT}/home/ark/.config/retroarch/cores"
strip --strip-unneeded build-3326/bin/Release/azahar_libretro.so
cp build-3326/bin/Release/azahar_libretro.so "${OUT}/home/ark/.config/retroarch/cores/"
cp src/citra_libretro/azahar_libretro.info "${OUT}/home/ark/.config/retroarch/cores/" 2>/dev/null || true

echo "Azahar core built in ${OUT}/home/ark/.config/retroarch/cores"
