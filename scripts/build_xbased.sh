#!/bin/bash
# xbased (original Xbox), the standalone SDL3 application, for dArkOS (Debian
# 13) only: it needs glibc 2.38+ and the g29p1 Mali driver of the 5.10 kernel,
# and takes the display through Vulkan VK_KHR_display.
#
# Built with clang (19 or later) against Debian's arm64 cross libraries. The
# other sources are fetched by the project's own script at pinned commits.
#
#   XBASED_PATCHES=0   build it as released, without the patches here
#   XBASED_PGO=0       build without the profile in patch/xbased-patch/
#   XBASED_PGO=gen     build one that records a profile, see below
#   XBASED_BUILD=dir, XBASED_OUT=dir   other folders; JOBS=n parallel jobs
#
# Output: output/opt/xbased
set -euo pipefail

USE_CCACHE=0 source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"

XBASED_URL="https://github.com/crazyriddler/xbased"
XBASED_COMMIT="b1f5ff00e85f73208a3e39dc9453126767786735" # v1.4.17
# The DXT to ETC2 encoder comes from hakuX-lr (GPL-3.0-or-later, as xbased).
ETC2_URL="https://raw.githubusercontent.com/portare-ch/hakuX-lr/fab4aacd7533f6c3d284305dde1e20946465287e/hw/xbox/hle/tex"
ETC2_SHA256=(
    "cc6ef4a8c83c9c590707ad164486b128017eef5d10bad6bdff3e64fe909d5ec3  etc2_enc.c"
    "c3a8a25eff74feba3d4d21daecf4f055ff7763d947ea4d0c1d9fe0c195da331f  etc2_enc.h"
)
SRC="${ROOT_DIR}/xbased"
DEPS_DIR="${ROOT_DIR}/build-deps/xbased"
BUILD_DIR="${XBASED_BUILD:-${SRC}/build/rk3326}"
OUT="${XBASED_OUT:-${ROOT_DIR}/output/opt/xbased}"
DEFAULTS="${ROOT_DIR}/scripts/xbased-defaults"
TRIPLET=aarch64-linux-gnu
JOBS="${JOBS:-$(nproc)}"

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

for tool in git cmake ninja python3 curl xz cargo rustc clang clang++ "${TRIPLET}-g++-14"; do
    command -v "${tool}" >/dev/null || fail "Missing build tool: ${tool}"
done
compgen -G "$(rustc --print target-libdir --target aarch64-unknown-linux-gnu)/libstd-*.rlib" >/dev/null ||
    fail "Missing Rust target. Install it with: rustup target add aarch64-unknown-linux-gnu"
# The folder is emptied at the end: never one with something else in it.
if [ -n "$(ls -A "${OUT}" 2>/dev/null)" ] && [ ! -f "${OUT}/xbased" ]; then
    fail "${OUT} holds something other than xbased."
fi
LLVM_BIN="$(dirname "$(clang -print-prog-name=ld.lld)")"
require_file "${LLVM_BIN}/ld.lld" "Install the lld package of the same version as clang."
GCC_INSTALL="$(dirname "$("${TRIPLET}-g++-14" -print-libgcc-file-name)")"
missing=()
for file in libz.so libdrm.so libgbm.so libudev.so libasound.so; do
    [ -e "/usr/lib/${TRIPLET}/${file}" ] || missing+=("${file}")
done
if [ "${#missing[@]}" -ne 0 ]; then
    echo "Error: missing arm64 development files: ${missing[*]}. Install them with:" >&2
    echo "  sudo dpkg --add-architecture arm64 && sudo apt update" >&2
    echo "  sudo apt install zlib1g-dev:arm64 libdrm-dev:arm64 libgbm-dev:arm64 \\" >&2
    echo "    libudev-dev:arm64 libasound2-dev:arm64" >&2
    exit 1
fi

if [ ! -d "${SRC}" ]; then
    git init -q "${SRC}"
    git -C "${SRC}" remote add origin "${XBASED_URL}"
fi
cd "${SRC}"
if ! git cat-file -e "${XBASED_COMMIT}^{commit}" 2>/dev/null; then
    git fetch --no-tags --depth 1 origin "${XBASED_COMMIT}"
fi
git checkout -q -f --detach "${XBASED_COMMIT}"
git clean -fdq -e build

# The project's script builds librashader for the machine it runs on, so that
# part is done here for arm64 instead, from the same commit.
mkdir -p "${DEPS_DIR}" build
sed '/^# librashader /,$d' tools/fetch_deps.sh > build/fetch_deps.sh
bash build/fetch_deps.sh "${DEPS_DIR}"

# librashader runs the shader presets (CRT filters, video signals). xbased
# loads it from its own folder; only the Vulkan part is of use.
LIBRA_REV="$(sed -n 's/^LIBRA_REV=//p' tools/fetch_deps.sh)"
LIBRA_SRC="${DEPS_DIR}/librashader-src"
LIBRA_OUT="${DEPS_DIR}/librashader"
RUST_TARGET=aarch64-unknown-linux-gnu
if [ ! -f "${LIBRA_OUT}/librashader.so" ] || [ "$(cat "${LIBRA_OUT}/.rev" 2>/dev/null)" != "${LIBRA_REV}" ]; then
    if [ "$(git -C "${LIBRA_SRC}" rev-parse HEAD 2>/dev/null)" != "${LIBRA_REV}" ]; then
        rm -rf "${LIBRA_SRC}"
        git init -q "${LIBRA_SRC}"
        git -C "${LIBRA_SRC}" fetch -q --depth 1 https://github.com/SnowflakePowered/librashader.git "${LIBRA_REV}"
        git -C "${LIBRA_SRC}" checkout -q FETCH_HEAD
    fi
    (
        cd "${LIBRA_SRC}"
        export CC_aarch64_unknown_linux_gnu="${TRIPLET}-gcc-14" CXX_aarch64_unknown_linux_gnu="${TRIPLET}-g++-14"
        export AR_aarch64_unknown_linux_gnu="${TRIPLET}-gcc-ar-14"
        export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER="${TRIPLET}-g++-14"
        export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUSTFLAGS="-C target-cpu=cortex-a35"
        export CARGO_BUILD_JOBS="${JOBS}"
        cargo run -q -p librashader-build-script -- --profile optimized --target "${RUST_TARGET}" \
            -- --no-default-features --features runtime-vulkan
    )
    mkdir -p "${LIBRA_OUT}"
    "${LLVM_BIN}/llvm-strip" --strip-unneeded -o "${LIBRA_OUT}/librashader.so" \
        "${LIBRA_SRC}/target/${RUST_TARGET}/optimized/librashader.so"
    echo "${LIBRA_REV}" > "${LIBRA_OUT}/.rev"
fi

if [ "${XBASED_PATCHES:-1}" != 0 ]; then
    for line in "${ETC2_SHA256[@]}"; do
        file="${line##* }"
        if ! (cd build && echo "${line}" | sha256sum -c --quiet - >/dev/null 2>&1); then
            curl -fsSL -o "build/${file}" "${ETC2_URL}/${file}"
            (cd build && echo "${line}" | sha256sum -c --quiet -) || fail "${file} is not the expected one."
        fi
        cp "build/${file}" hw/xbox/hle/tex/
    done
    for patch_file in "${ROOT_DIR}"/patch/xbased-patch/xbased-*.patch; do
        [ -f "${patch_file}" ] || continue
        echo "Applying ${patch_file##*/}..."
        git apply "${patch_file}"
    done
fi

# No outline atomics: they pick between LSE and the plain instructions at run
# time, and the A35 has no LSE.
FLAGS="--gcc-install-dir=${GCC_INSTALL} -mcpu=cortex-a35 -mno-outline-atomics -fomit-frame-pointer"
LINK_FLAGS="--ld-path=${LLVM_BIN}/ld.lld -Wl,-O2 -Wl,--thinlto-jobs=${JOBS}"
# Profile-guided optimisation with the profile in patch/xbased-patch/, recorded on an RK3326.
# To record a new one, build with XBASED_PGO=gen, play on the console with
# LLVM_PROFILE_FILE=/some/folder/%p.profraw set, close the game, then:
#   llvm-profdata merge -o xbased.profdata *.profraw && xz -9 xbased.profdata
PROFILE_XZ="${ROOT_DIR}/patch/xbased-patch/xbased.profdata.xz"
case "${XBASED_PGO:-1}" in
    0) ;;
    gen)
        # The arm64 profile runtime is only in Debian's arm64 package of clang.
        CLANG_MAJOR="$(clang -dumpversion | cut -d. -f1)"
        RT_DIR="${ROOT_DIR}/build-deps/clang-rt-${CLANG_MAJOR}"
        if [ ! -d "${RT_DIR}/resource" ]; then
            mkdir -p "${RT_DIR}/resource/lib/aarch64-unknown-linux-gnu"
            (cd "${RT_DIR}" && apt-get download "libclang-rt-${CLANG_MAJOR}-dev:arm64" &&
                dpkg-deb -x "libclang-rt-${CLANG_MAJOR}-dev"_*_arm64.deb .)
            find "${RT_DIR}/usr" -name libclang_rt.profile-aarch64.a -exec cp {} \
                "${RT_DIR}/resource/lib/aarch64-unknown-linux-gnu/libclang_rt.profile.a" \;
            ln -s "$(clang -print-resource-dir)/include" "${RT_DIR}/resource/include"
        fi
        FLAGS+=" -fprofile-instr-generate -fprofile-update=atomic -resource-dir=${RT_DIR}/resource"
        ;;
    *)
        if [ -f "${PROFILE_XZ}" ]; then
            # Named by its checksum: another profile then recompiles everything.
            PROFILE="${SRC}/build/xbased-$(cksum < "${PROFILE_XZ}" | cut -d' ' -f1).profdata"
            xz -dc "${PROFILE_XZ}" > "${PROFILE}"
            # Code that changed since the profile was recorded goes without one.
            FLAGS+=" -fprofile-instr-use=${PROFILE} -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date"
        fi
        ;;
esac

export PKG_CONFIG_LIBDIR="/usr/lib/${TRIPLET}/pkgconfig:/usr/share/pkgconfig"
cmake -S native -B "${BUILD_DIR}" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
    -DCMAKE_LIBRARY_ARCHITECTURE="${TRIPLET}" \
    -DCMAKE_C_COMPILER="$(command -v clang)" -DCMAKE_CXX_COMPILER="$(command -v clang++)" \
    -DCMAKE_ASM_COMPILER="$(command -v clang)" \
    -DCMAKE_C_COMPILER_TARGET="${TRIPLET}" -DCMAKE_CXX_COMPILER_TARGET="${TRIPLET}" \
    -DCMAKE_ASM_COMPILER_TARGET="${TRIPLET}" \
    -DCMAKE_AR="${LLVM_BIN}/llvm-ar" -DCMAKE_RANLIB="${LLVM_BIN}/llvm-ranlib" \
    -DCMAKE_C_FLAGS="${FLAGS}" -DCMAKE_CXX_FLAGS="${FLAGS}" -DCMAKE_ASM_FLAGS="${FLAGS}" \
    -DCMAKE_EXE_LINKER_FLAGS="${LINK_FLAGS}" -DCMAKE_SHARED_LINKER_FLAGS="${LINK_FLAGS}" \
    -DNC_DEPS="${DEPS_DIR}" -DXBASED_LTO=ON \
    -DSDL_X11=OFF -DSDL_WAYLAND=OFF -DSDL_KMSDRM=ON -DSDL_UNIX_CONSOLE_BUILD=ON
cmake --build "${BUILD_DIR}" --target xbased -j "${JOBS}"

rm -rf "${OUT}"
mkdir -p "${OUT}"
"${LLVM_BIN}/llvm-strip" -o "${OUT}/xbased" "${BUILD_DIR}/xbased"
cp -R "${BUILD_DIR}/fonts" "${OUT}/fonts"
# The rest of the official package. Mods, cheats and shader presets are chosen
# in the menus and all off at first.
cp -R mods cheats shaders licenses "${OUT}/"
mv "${OUT}/mods/README.md" "${OUT}/MODS.md"
cp "${DEPS_DIR}/librashader/librashader.so" "${OUT}/"
cp LICENSE COPYING "${OUT}/"
cp "${DEFAULTS}/xbased.ini" "${OUT}/"
echo "=== xbased done ==="
ls -lh "${OUT}"
