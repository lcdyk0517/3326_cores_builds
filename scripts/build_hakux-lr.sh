#!/bin/bash
# hakuX-lr (original Xbox) libretro core for RK3326, dArkOS (Debian 13) only:
# it needs glibc 2.38+, RetroArch's vulkan video driver and the g29p1 Mali
# driver of the 5.10 kernel.
#
# Built with clang (19 or later) against Debian's arm64 cross libraries
# (g++-14-aarch64-linux-gnu); the SDK only provides zlib. Rust builds the DSP
# JIT behind the "Full DSP" audio option.
#
#   HAKUX_PGO=0        build without the profile in patch/hakux-lr-patch/
#   HAKUX_PGO=gen      build one that records a profile, see below
#   HAKUX_BUILD=dir, HAKUX_OUT=dir   other folders; JOBS=n parallel jobs
#
# Output: output/home/ark/.config/retroarch/cores/hakux-lr_libretro.{so,info}
set -euo pipefail

USE_CCACHE=0 source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
setup_rust_aarch64

HAKUX_URL="https://github.com/portare-ch/hakuX-lr.git"
HAKUX_COMMIT="fab4aacd7533f6c3d284305dde1e20946465287e"
CORE_DIR="${ROOT_DIR}/hakux-lr"
DEPS_DIR="${CORE_DIR}/build/deps"
BUILD_DIR="${HAKUX_BUILD:-${CORE_DIR}/build/rk3326}"
OUTPUT_DIR="${HAKUX_OUT:-${ROOT_DIR}/output/home/ark/.config/retroarch/cores}"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
JOBS="${JOBS:-$(nproc)}"

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

for tool in git cmake ninja python3 xz clang clang++ aarch64-linux-gnu-g++-14; do
    command -v "${tool}" >/dev/null || fail "Missing build tool: ${tool}"
done
LLVM_BIN="$(dirname "$(clang -print-prog-name=ld.lld)")"
require_file "${LLVM_BIN}/ld.lld" "Install the lld package of the same version as clang."
GCC_INSTALL="$(dirname "$(aarch64-linux-gnu-g++-14 -print-libgcc-file-name)")"

if [ ! -d "${CORE_DIR}" ]; then
    git init -q "${CORE_DIR}"
    git -C "${CORE_DIR}" remote add origin "${HAKUX_URL}"
fi
cd "${CORE_DIR}"
if ! git cat-file -e "${HAKUX_COMMIT}^{commit}" 2>/dev/null; then
    git fetch --no-tags --depth 1 origin "${HAKUX_COMMIT}"
fi
git checkout -q -f --detach "${HAKUX_COMMIT}"
git clean -fdq -e build
# The project's own script fetches FEX and the other sources at pinned commits
# and wants them unchanged: FEX without the patches of an earlier build.
if [ -d "${DEPS_DIR}/fex/.git" ]; then
    git -C "${DEPS_DIR}/fex" checkout -q -f .
    git -C "${DEPS_DIR}/fex" clean -fdq FEXCore
fi
python3 tools/native/linux-deps.py --dest "${DEPS_DIR}"

for patch_file in "${ROOT_DIR}"/patch/hakux-lr-patch/hakux-lr-*.patch; do
    [ -f "${patch_file}" ] || continue
    echo "Applying ${patch_file##*/}..."
    git apply "${patch_file}"
done
for patch_file in "${ROOT_DIR}"/patch/hakux-lr-patch/hakux-fex-*.patch; do
    [ -f "${patch_file}" ] || continue
    echo "Applying ${patch_file##*/}..."
    git -C "${DEPS_DIR}/fex" apply "${patch_file}"
done

# zlib alone: the rest of the SDK's libc is older than the one built against.
ZLIB_DIR="${CORE_DIR}/build/zlib"
mkdir -p "${ZLIB_DIR}/include" "${ZLIB_DIR}/lib"
cp "${SYSROOT}/usr/include/zlib.h" "${SYSROOT}/usr/include/zconf.h" "${ZLIB_DIR}/include/"
cp -L "${SYSROOT}/usr/lib/aarch64-linux-gnu/libz.so" "${ZLIB_DIR}/lib/libz.so"

TARGET_FLAGS="--gcc-install-dir=${GCC_INSTALL} -mcpu=cortex-a35 -mno-outline-atomics -isystem ${ZLIB_DIR}/include"
LINK_FLAGS="--ld-path=${LLVM_BIN}/ld.lld -L${ZLIB_DIR}/lib -Wl,-O2"
# Profile-guided optimisation with the profile in patch/hakux-lr-patch/, recorded on an RK3326.
# To record a new one, build with HAKUX_PGO=gen, play on the console with
# LLVM_PROFILE_FILE=/some/folder/%p.profraw set, close RetroArch, then:
#   llvm-profdata merge -o hakux-lr.profdata *.profraw && xz -9 hakux-lr.profdata
case "${HAKUX_PGO:-1}" in
    0) ;;
    gen)
        # The arm64 profile runtime is only in Debian's arm64 package of clang.
        CLANG_MAJOR="$(clang -dumpversion | cut -d. -f1)"
        RT_DIR="${CORE_DIR}/build/clang-rt-${CLANG_MAJOR}"
        if [ ! -d "${RT_DIR}/resource" ]; then
            mkdir -p "${RT_DIR}/resource/lib/aarch64-unknown-linux-gnu"
            (cd "${RT_DIR}" && apt-get download "libclang-rt-${CLANG_MAJOR}-dev:arm64" &&
                dpkg-deb -x "libclang-rt-${CLANG_MAJOR}-dev"_*_arm64.deb .)
            find "${RT_DIR}/usr" -name libclang_rt.profile-aarch64.a -exec cp {} \
                "${RT_DIR}/resource/lib/aarch64-unknown-linux-gnu/libclang_rt.profile.a" \;
            ln -s "$(clang -print-resource-dir)/include" "${RT_DIR}/resource/include"
        fi
        TARGET_FLAGS+=" -fprofile-instr-generate -fprofile-update=atomic -resource-dir=${RT_DIR}/resource"
        ;;
    *)
        # Named by its checksum: another profile then recompiles everything.
        PROFILE_XZ="${ROOT_DIR}/patch/hakux-lr-patch/hakux-lr.profdata.xz"
        PROFILE="${CORE_DIR}/build/hakux-lr-$(cksum < "${PROFILE_XZ}" | cut -d' ' -f1).profdata"
        xz -dc "${PROFILE_XZ}" > "${PROFILE}"
        # Code that changed since the profile was recorded goes without one.
        TARGET_FLAGS+=" -fprofile-instr-use=${PROFILE} -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date"
        ;;
esac
export CARGO_BUILD_TARGET=aarch64-unknown-linux-gnu
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=aarch64-linux-gnu-gcc-14
export RUSTFLAGS="-C target-cpu=cortex-a35"

cmake -S native -B "${BUILD_DIR}" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
    -DCMAKE_C_COMPILER="$(command -v clang)" -DCMAKE_CXX_COMPILER="$(command -v clang++)" \
    -DCMAKE_ASM_COMPILER="$(command -v clang)" \
    -DCMAKE_C_COMPILER_TARGET=aarch64-linux-gnu -DCMAKE_CXX_COMPILER_TARGET=aarch64-linux-gnu \
    -DCMAKE_ASM_COMPILER_TARGET=aarch64-linux-gnu \
    -DCMAKE_AR="${LLVM_BIN}/llvm-ar" -DCMAKE_RANLIB="${LLVM_BIN}/llvm-ranlib" \
    -DCMAKE_C_FLAGS="${TARGET_FLAGS}" -DCMAKE_CXX_FLAGS="${TARGET_FLAGS}" -DCMAKE_ASM_FLAGS="${TARGET_FLAGS}" \
    -DCMAKE_EXE_LINKER_FLAGS="${LINK_FLAGS}" -DCMAKE_SHARED_LINKER_FLAGS="${LINK_FLAGS}" \
    -DHAKUX_CPU=fex -DHAKUX_LTO=ON -DHAKUX_BUILD_TESTS=OFF \
    -DHAKUX_FEX_DIR="${DEPS_DIR}/fex" -DNC_DEPS="${DEPS_DIR}" \
    -DHAKUX_BUILD_LIBRETRO=ON -DHAKUX_LR_END_PROCESS=ON \
    -DHAKUX_VERSION="${HAKUX_COMMIT:0:10}"
# cargo puts a cross build one folder deeper than the project looks for it
mkdir -p "${BUILD_DIR}/dsp-jit/release"
ln -sfn "../${CARGO_BUILD_TARGET}/release/libdsp56300_emu_ffi.a" "${BUILD_DIR}/dsp-jit/release/libdsp56300_emu_ffi.a"
cmake --build "${BUILD_DIR}" --target hakux_libretro -j "${JOBS}"

mkdir -p "${OUTPUT_DIR}"
"${LLVM_BIN}/llvm-strip" --strip-unneeded -o "${OUTPUT_DIR}/hakux-lr_libretro.so" "${BUILD_DIR}/hakux-lr_libretro.so"
cp native/libretro/hakux-lr_libretro.info "${OUTPUT_DIR}/"
echo "=== hakuX-lr done ==="
ls -lh "${OUTPUT_DIR}"/hakux-lr_libretro.*
