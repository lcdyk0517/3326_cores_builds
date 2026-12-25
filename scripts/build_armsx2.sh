#!/bin/bash
# ARMSX2 (PS2), the PCSX2 fork with ARM64 recompilers: the standalone SDL
# frontend, which takes the display through Vulkan VK_KHR_display.
#
# It needs clang (the ARM64 memory code uses preserve_most) and is cross-built
# against Debian trixie's arm64 libraries. A system with an older glibc runs the
# .glibc242 copy with /opt/glibc-2.42 and the libraries in /opt/armsx2/lib.
# The libraries ARMSX2 pins (SDL3, shaderc, FreeType, ...) are linked in from
# its own dependency script, so nothing outside this repository is needed but
# Debian packages.
#
#   ARMSX2_SRC=dir   use another checkout; it is reset to the tag
#   ARMSX2_PGO=0     build without the profile in patch/
#   ARMSX2_PGO=gen   build one that records a profile, see below
#   JOBS=n           parallel jobs
set -e
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"

TAG=3.0.5
SRC="${ARMSX2_SRC:-${ROOT_DIR}/armsx2}"
DEPS_DIR="${ROOT_DIR}/build-deps/armsx2"
DEFAULTS="${ROOT_DIR}/scripts/armsx2-defaults"
OUT="${ROOT_DIR}/output/opt/armsx2"
GLIBC242="${GLIBC242_DIR:-/opt/glibc-2.42}"
JOBS="${JOBS:-$(nproc)}"
TRIPLET=aarch64-linux-gnu
LIBDIR="/usr/lib/${TRIPLET}"
SYSROOT="${ARMSX2_SYSROOT:-}"
LIBDIR="${SYSROOT:+${SYSROOT}}/usr/lib/${TRIPLET}"
INCLUDEDIR="${SYSROOT:+${SYSROOT}}/usr/include"
BUILD="${SRC}/build-handheld"

setup_glibc14_toolchain "${TRIPLET}"
for tool in clang clang++ cmake ninja patchelf xz shasum curl; do
    command -v "${tool}" >/dev/null || { echo "Error: ${tool} not found." >&2; exit 1; }
done
LLVM_BIN="$(dirname "$(clang -print-prog-name=ld.lld)")"
require_file "${LLVM_BIN}/ld.lld" "Install the lld package of the same version as clang (19 or later)."
missing=()
for file in libudev.so libdbus-1.so libfontconfig.so libcurl.so libz.so libasound.so; do
    [ -f "${LIBDIR}/${file}" ] || missing+=("${file}")
done
[ -f "${INCLUDEDIR}/vulkan/vulkan.h" ] || missing+=(vulkan.h)
if [ "${#missing[@]}" -ne 0 ]; then
    echo "Error: missing arm64 development files: ${missing[*]}. Install them with:" >&2
    echo "  sudo dpkg --add-architecture arm64 && sudo apt update" >&2
    echo "  sudo apt install libudev-dev:arm64 libdbus-1-dev:arm64 libfontconfig-dev:arm64 \\" >&2
    echo "    libcurl4-openssl-dev:arm64 zlib1g-dev:arm64 libasound2-dev:arm64 libvulkan-dev:arm64" >&2
    exit 1
fi

[ -d "${SRC}" ] || git clone --filter=blob:none https://github.com/ARMSX2/ARMSX2.git "${SRC}"
cd "${SRC}"
git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null || git fetch --depth 1 origin tag "${TAG}"
git checkout -q -f "${TAG}"
git clean -fdxq
for patch_file in "${ROOT_DIR}"/patch/armsx2*.patch; do
    echo "Applying $(basename "${patch_file}")"
    git apply "${patch_file}"
done

write_toolchain() {
    local file="$1" cc="$2" cxx="$3" ar="$4" ranlib="$5" extra="$6"
    cat > "${file}" << TCEOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER "${cc}")
set(CMAKE_CXX_COMPILER "${cxx}")
set(CMAKE_AR "${ar}")
set(CMAKE_RANLIB "${ranlib}")
set(CMAKE_STRIP "$(command -v "${TRIPLET}-strip")")
set(CMAKE_LIBRARY_ARCHITECTURE ${TRIPLET})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
${extra}
TCEOF
}
SYSROOT_CMAKE=""
SYSROOT_FLAGS=""
CLANG_SYSROOT_FLAGS=""
if [ -n "${SYSROOT}" ]; then
    SYSROOT_CMAKE="set(CMAKE_SYSROOT \"${SYSROOT}\")
set(CMAKE_FIND_ROOT_PATH \"${SYSROOT}\")
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)"
    SYSROOT_FLAGS="--sysroot=${SYSROOT}"
    GCC14_DIR="$(ls -d "${SYSROOT}"/usr/lib/gcc/${TRIPLET}/* 2>/dev/null | head -1)"
    [ -n "${GCC14_DIR}" ] && CLANG_SYSROOT_FLAGS="--sysroot=${SYSROOT} --gcc-install-dir=${GCC14_DIR}"
fi
CLANG_TOOLCHAIN="${ROOT_DIR}/build-deps/armsx2-clang.cmake"
GCC_TOOLCHAIN="${ROOT_DIR}/build-deps/armsx2-gcc.cmake"
mkdir -p "${ROOT_DIR}/build-deps"
write_toolchain "${GCC_TOOLCHAIN}" "$(command -v "${TRIPLET}-gcc-14")" "$(command -v "${TRIPLET}-g++-14")" \
    "$(command -v "${TRIPLET}-gcc-ar-14")" "$(command -v "${TRIPLET}-gcc-ranlib-14")" "${SYSROOT_CMAKE}"
write_toolchain "${CLANG_TOOLCHAIN}" "$(command -v clang)" "$(command -v clang++)" \
    "${LLVM_BIN}/llvm-ar" "${LLVM_BIN}/llvm-ranlib" "${SYSROOT_CMAKE}
set(CMAKE_C_COMPILER_TARGET ${TRIPLET})
set(CMAKE_CXX_COMPILER_TARGET ${TRIPLET})"

if [ -n "${SYSROOT}" ]; then
    export PKG_CONFIG_LIBDIR="${DEPS_DIR}/lib/pkgconfig:${DEPS_DIR}/share/pkgconfig:${LIBDIR}/pkgconfig:${SYSROOT}/usr/share/pkgconfig"
    export PKG_CONFIG_PATH="${PKG_CONFIG_LIBDIR}" PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"
else
    export PKG_CONFIG_LIBDIR="${DEPS_DIR}/lib/pkgconfig:${DEPS_DIR}/share/pkgconfig:${LIBDIR}/pkgconfig:/usr/share/pkgconfig"
    export PKG_CONFIG_PATH="${PKG_CONFIG_LIBDIR}" PKG_CONFIG_SYSROOT_DIR=""
fi
# ARMv8.0 without LSE. ARMSX2 only leaves the target alone when -march is given.
TARGET_FLAGS="-march=armv8-a+crc+crypto -mtune=cortex-a35"

# ARMSX2's script, cross-compiling through the toolchain file. Its one autoconf
# package gets --host. Rebuilt when the script or its patches change.
DEPS_SCRIPT=.github/workflows/scripts/linux/build-dependencies-runner.sh
DEPS_HASH="$(cat "${DEPS_SCRIPT}" .github/workflows/scripts/common/*.patch "${GCC_TOOLCHAIN}" | sha256sum | cut -d' ' -f1)"
if [ "$(cat "${DEPS_DIR}/.stamp" 2>/dev/null)" != "${DEPS_HASH}" ]; then
    WORK="${ROOT_DIR}/build-deps/armsx2-work"
    rm -rf "${DEPS_DIR}" "${WORK}"
    mkdir -p "${WORK}"
    sed 's~\./configure --prefix=~./configure --host='"${TRIPLET}"' --prefix=~' "${DEPS_SCRIPT}" \
        > "$(dirname "${DEPS_SCRIPT}")/build-dependencies-cross.sh"
    (
        cd "${WORK}"
        export CMAKE_TOOLCHAIN_FILE="${GCC_TOOLCHAIN}" CMAKE_GENERATOR=Ninja
        export CFLAGS="${TARGET_FLAGS} -mno-outline-atomics ${SYSROOT_FLAGS}" CXXFLAGS="${TARGET_FLAGS} -mno-outline-atomics ${SYSROOT_FLAGS}"
        ARMSX2_DEPS_STATIC=1 bash "${SRC}/$(dirname "${DEPS_SCRIPT}")/build-dependencies-cross.sh" "${DEPS_DIR}"
    )
    rm -rf "${WORK}"
    echo "${DEPS_HASH}" > "${DEPS_DIR}/.stamp"
fi
[ "${ARMSX2_DEPS_ONLY:-0}" = 0 ] || exit 0

# Clang leaves the frame pointer in on ARM64; without it x29 is one more
# register. No outline atomics: they only pick between LSE and the plain
# instructions at run time, and the A35 has no LSE.
FLAGS="${TARGET_FLAGS} -mno-outline-atomics -fomit-frame-pointer ${CLANG_SYSROOT_FLAGS}"

# Profile-guided optimisation with the profile in patch/, recorded on an RK3326.
# To record a new one, build with ARMSX2_PGO=gen, play on the console with
# LLVM_PROFILE_FILE=/some/folder/%p.profraw set, leave the emulator through its
# menu, then:
#   llvm-profdata merge -o armsx2.profdata *.profraw && xz -9 armsx2.profdata
# This is clang's source-level profile, which other clang versions can read.
PGO_FLAGS=""
case "${ARMSX2_PGO:-1}" in
    0) ;;
    gen)
        # The arm64 profile runtime is only in Debian's arm64 package of clang.
        CLANG_MAJOR="$(clang -dumpversion | cut -d. -f1)"
        RT_DIR="${ROOT_DIR}/build-deps/clang-rt-${CLANG_MAJOR}"
        if [ ! -d "${RT_DIR}/resource" ]; then
            rm -rf "${RT_DIR}"
            mkdir -p "${RT_DIR}/resource/lib/aarch64-unknown-linux-gnu"
            (cd "${RT_DIR}" && apt-get download "libclang-rt-${CLANG_MAJOR}-dev:arm64" &&
                dpkg-deb -x "libclang-rt-${CLANG_MAJOR}-dev"_*_arm64.deb .)
            find "${RT_DIR}/usr" -name libclang_rt.profile-aarch64.a -exec cp {} \
                "${RT_DIR}/resource/lib/aarch64-unknown-linux-gnu/libclang_rt.profile.a" \;
            ln -s "$(clang -print-resource-dir)/include" "${RT_DIR}/resource/include"
        fi
        PGO_FLAGS="-fprofile-instr-generate -fprofile-update=atomic -resource-dir=${RT_DIR}/resource"
        ;;
    *)
        PROFILE="${ROOT_DIR}/build-deps/armsx2.profdata"
        xz -dc "${ROOT_DIR}/patch/armsx2.profdata.xz" > "${PROFILE}"
        # Code that changed since the profile was recorded goes without one.
        PGO_FLAGS="-fprofile-instr-use=${PROFILE} -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date"
        ;;
esac
FLAGS="${FLAGS} ${PGO_FLAGS}"
LINK_FLAGS="--ld-path=${LLVM_BIN}/ld.lld ${CLANG_SYSROOT_FLAGS} -Wl,--gc-sections -Wl,--as-needed -Wl,--thinlto-jobs=${JOBS}"

rm -rf "${BUILD}"
cmake -G Ninja -B "${BUILD}" -S "${SRC}" \
    -DCMAKE_TOOLCHAIN_FILE="${CLANG_TOOLCHAIN}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS="${FLAGS} -flto=thin" \
    -DCMAKE_CXX_FLAGS="${FLAGS} -flto=thin" \
    -DCMAKE_EXE_LINKER_FLAGS="${LINK_FLAGS}" \
    -DCMAKE_PREFIX_PATH="${DEPS_DIR}" \
    -DENABLE_SDL_FRONTEND=ON -DENABLE_QT_UI=OFF -DENABLE_LIBRETRO=OFF \
    -DENABLE_TESTS=OFF -DENABLE_RECOMPILER_TEST_HOOKS=OFF \
    -DX11_API=OFF -DWAYLAND_API=OFF -DUSE_BACKTRACE=OFF
ninja -C "${BUILD}" -j"${JOBS}" pcsx2-sdl
bash .github/workflows/scripts/linux/check-no-lse.sh "${BUILD}/bin/armsx2-sdl" "${LLVM_BIN}/llvm-objdump"

# Next to the binary: shaders, GameDB and fonts, then what this repository adds
# (Chinese translation, CJK font, patches.zip).
rm -rf "${OUT}"
mkdir -p "${OUT}/bin"
"${TRIPLET}-strip" -o "${OUT}/bin/armsx2-sdl" "${BUILD}/bin/armsx2-sdl"
cp -a "${BUILD}/bin/resources" "${OUT}/bin/resources"
cp -a "${DEFAULTS}/resources-extra/." "${OUT}/bin/resources/"
patchelf --set-rpath /opt/armsx2/lib "${OUT}/bin/armsx2-sdl"
cp "${OUT}/bin/armsx2-sdl" "${OUT}/bin/armsx2-sdl.glibc242"
patchelf --set-interpreter "${GLIBC242}/64/lib/ld-linux-aarch64.so.1" \
    --force-rpath --set-rpath "/opt/armsx2/lib:${GLIBC242}/64/lib:/usr/lib/aarch64-linux-gnu:/lib/aarch64-linux-gnu" \
    "${OUT}/bin/armsx2-sdl.glibc242"
cp "${DEFAULTS}/PCSX2.ini.template" "${OUT}/PCSX2.ini.template"
ls -lh "${OUT}/bin"
