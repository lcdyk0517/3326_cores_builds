#!/bin/bash
set -euo pipefail

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

VERSION="${2:-all}"
case "${VERSION}" in
    all|modern|2021) ;;
    *) fail "Usage: $0 [ROOT] [all|modern|2021]" ;;
esac
[ "$#" -le 2 ] || fail "Usage: $0 [ROOT] [all|modern|2021]"

# The shared Clang toolchain does not need common.sh's SDK GCC ccache shims.
USE_CCACHE=0 source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
export SDK_DIR="${ROOT_DIR}/rk3326-sdk-proper"
require_sdk
CORE_DIR="${ROOT_DIR}/ppsspp"
OUTPUT_DIR="${ROOT_DIR}/output/opt"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
TOOLCHAIN="${ROOT_DIR}/scripts/cmake/ppsspp-rk3326.cmake"
LLVM_STRIP="/usr/lib/llvm-21/bin/llvm-strip"
# SDL3 to build against: the stage scripts/build_sdl3.sh installs. At runtime the program uses
# the system's libSDL3.so.0 and libSDL3_ttf.so.0. The rotation variant of SDL3 is the system's
# business (the console installs it on boot): it turns the OpenGL backend, while Vulkan reads
# console_detect itself and turns the image in the app.
SDL3_STAGE="${ROOT_DIR}/output/sdl3-stage"

PPSSPP_BASE="facf1f401c5fe1cf56c66463352c80ec1f2f7419"  # v2.0.2
PPSSPP_2021_BASE="ce0a45cf0fcdd5bebf32208b9998f68dfc1107b7"
FFMPEG_2021_BASE="a5baf97df4579b4614cd5e643241c7acfc36b0c4"

# Do not inherit another SDK's compiler flags, headers, libraries or pkg-config.
unset CC CXX CPP AS AR LD RANLIB STRIP CFLAGS CXXFLAGS CPPFLAGS ASFLAGS LDFLAGS
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH LIBRARY_PATH
unset COMPILER_PATH GCC_EXEC_PREFIX CMAKE_PREFIX_PATH CMAKE_INCLUDE_PATH CMAKE_LIBRARY_PATH
unset CMAKE_TOOLCHAIN_FILE PKG_CONFIG_PATH PKG_CONFIG_DIR FFMPEG_DIR MAKEFLAGS MFLAGS
unset PKG_CONFIG_SYSTEM_INCLUDE_PATH PKG_CONFIG_SYSTEM_LIBRARY_PATH PKG_CONFIG_ARGN
export SDKTARGETSYSROOT="${SYSROOT}" SDK_MULTIARCH=aarch64-linux-gnu
export PKG_CONFIG=/usr/bin/pkg-config
export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"
export PKG_CONFIG_LIBDIR="${SYSROOT}/usr/lib/aarch64-linux-gnu/pkgconfig:${SYSROOT}/usr/lib/pkgconfig:${SYSROOT}/usr/share/pkgconfig:${SYSROOT}/lib/aarch64-linux-gnu/pkgconfig"

require_file "${TOOLCHAIN}" "The canonical RK3326 A35-Clang toolchain is required."
[ -d "${SYSROOT}" ] || fail "Missing old glibc SDK sysroot: ${SYSROOT}"
[ -d "${SDK_DIR}/gcc-aarch64/lib/gcc/aarch64-linux-gnu/8.3.0" ] || \
    fail "Missing GCC 8.3 C++ ABI support in ${SDK_DIR}"
for tool in git cmake ninja tar grep tail cp; do
    command -v "${tool}" >/dev/null || fail "Missing build tool: ${tool}"
done
for tool in "${ROOT_DIR}/scripts/a35-clang" "${ROOT_DIR}/scripts/a35-clang++" \
    /usr/bin/clang /usr/bin/clang++ /usr/bin/aarch64-linux-gnu-ld.bfd \
    /usr/bin/pkg-config /usr/lib/llvm-21/bin/llvm-ar /usr/lib/llvm-21/bin/llvm-ranlib "${LLVM_STRIP}"; do
    [ -x "${tool}" ] || fail "Missing executable: ${tool}"
done

prepare_source() {
    local source_dir="$1" base="$2" actual
    if [ ! -e "${source_dir}" ] && [ ! -L "${source_dir}" ]; then
        if [ ! -e "${CORE_DIR}" ] && [ ! -L "${CORE_DIR}" ]; then
            git -c url.https://github.com/.insteadOf=git@github.com: clone \
                --no-checkout --no-tags --depth 1 \
                https://github.com/hrydgard/ppsspp.git "${CORE_DIR}"
        fi
        [ -e "${CORE_DIR}/.git" ] || fail "Not a PPSSPP checkout: ${CORE_DIR}"
        if ! git -C "${CORE_DIR}" cat-file -e "${base}^{commit}" 2>/dev/null; then
            git -C "${CORE_DIR}" fetch --no-tags --depth 1 origin "${base}" || \
                fail "Cannot fetch exact PPSSPP commit ${base}"
        fi
        git -C "${CORE_DIR}" worktree add --detach "${source_dir}" "${base}"
    fi

    [ -e "${source_dir}/.git" ] || fail "Refusing existing non-checkout: ${source_dir}"
    actual="$(git -C "${source_dir}" rev-parse HEAD)"
    [ "${actual}" = "${base}" ] || \
        fail "${source_dir}: expected HEAD ${base}, found ${actual}; existing work left untouched"
}

apply_patch() {
    local source_dir="$1" patch_file="$2"
    if git -C "${source_dir}" apply --reverse --check "${patch_file}" 2>/dev/null; then
        printf 'Already applied: %s\n' "${patch_file}"
    elif git -C "${source_dir}" apply --check "${patch_file}"; then
        git -C "${source_dir}" apply "${patch_file}"
    else
        fail "Patch does not match ${source_dir}: ${patch_file}; no patch changes made"
    fi
}

add_gamepad_mapping() {
    local pad_db="$1" mapping
    local plain_guid=190000004b4800000011000000010000
    local crc_guid=1900bb3e4b4800000011000000010000
    require_file "${pad_db}" "The GO-Super controller database is required."
    # SDL's evdev mapping omits Start/Select/Fn and wins over a zero-CRC GUID.
    # Append exactly one CRC-qualified mapping, only when it is not already there.
    if ! grep -q "^${crc_guid}," "${pad_db}"; then
        mapping="$(grep -m 1 "^${plain_guid}," "${pad_db}")" || \
            fail "Missing GO-Super Gamepad mapping in ${pad_db}"
        [ -z "$(tail -c 1 "${pad_db}")" ] || printf '\n' >> "${pad_db}"
        printf '%s,%s\n' "${crc_guid}" "${mapping#*,}" >> "${pad_db}"
    fi
}

build_ppsspp() {
    local version="$1" base source_dir patch_file extra_patch output_name binary test_target
    local extra_patches=()
    local component ffmpeg_dir actual submodule_status
    local profile=""
    local extra_cmake_args=()
    case "${version}" in
        modern)
            base="${PPSSPP_BASE}"
            source_dir="${ROOT_DIR}/ppsspp-v2.0.2"
            patch_file="${ROOT_DIR}/patch/ppsspp.patch"
            # FFmpeg's own NEON code, from the same FFmpeg release as the bundled one (3.0.2)
            extra_patches+=("${ROOT_DIR}/patch/ppsspp-ffmpeg-neon.patch")
            output_name=ppsspp-64
            binary=PPSSPPGold
            test_target=PPSSPPUnitTest
            require_file "${SDL3_STAGE}/lib/cmake/SDL3/SDL3Config.cmake" \
                "Run scripts/build_sdl3.sh first: it installs the SDL3 stage to build against."
            require_file "${SYSROOT}/usr/lib/cmake/SDL3_ttf/SDL3_ttfConfig.cmake" "The SDK's SDL3_ttf package is required to build against."
            require_file "${SYSROOT}/usr/lib/libSDL3_ttf.so.0" "The SDK's SDL3_ttf library is required to link against."
            # Clang profile of PPSSPP itself, about 20% faster with ThinLTO. It's from a build with
            # -fprofile-instr-generate -fprofile-update=atomic that ran ten games on the console,
            # half a minute each (Vulkan). Code that changed since is just built without it, so it only
            # needs a new one when the speed gain gets lost.
            profile="${ROOT_DIR}/patch/ppsspp.profdata.xz"
            require_file "${profile}" "The PPSSPP profile is required."
            command -v xz >/dev/null || fail "Missing build tool: xz"
            extra_cmake_args+=(
                "-DPPSSPP_PROFILE:FILEPATH=${source_dir}/build-rk3326-vulkan/ppsspp.profdata"
                "-DSDL3_DIR=${SDL3_STAGE}/lib/cmake/SDL3"
                "-DSDL3_ttf_DIR=${SYSROOT}/usr/lib/cmake/SDL3_ttf"
                # An empty override selects modern PPSSPP's bundled ext/ffmpeg-build.
                "-DFFMPEG_DIR:PATH="
                # The toolchain's linker flags, spelled out so that an earlier configure of
                # this build tree cannot leave a different value in the cache.
                "-DCMAKE_EXE_LINKER_FLAGS=--ld-path=/usr/bin/aarch64-linux-gnu-ld.bfd -L${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,${SYSROOT}/lib/aarch64-linux-gnu"
            )
            ;;
        2021)
            base="${PPSSPP_2021_BASE}"
            source_dir="${ROOT_DIR}/ppsspp-2021-rk3326"
            patch_file="${ROOT_DIR}/patch/ppsspp-2021.patch"
            output_name=ppsspp-2021-64
            binary=PPSSPPSDL
            test_target=unitTest
            require_file "${ROOT_DIR}/scripts/cmake/SDL2/SDL2Config.cmake" "The SDK SDL2 CMake package is required."
            require_file "${SYSROOT}/usr/include/SDL2/SDL.h" "Old-SDK SDL2 headers are required."
            require_file "${SYSROOT}/usr/lib/aarch64-linux-gnu/libSDL2-2.0.so.0" "Old-SDK SDL2 is required."
            # The pinned FFmpeg archives require the original non-PIE executable layout.
            extra_cmake_args+=(
                "-DSDL2_DIR=${ROOT_DIR}/scripts/cmake/SDL2"
                "-DCMAKE_EXE_LINKER_FLAGS=--ld-path=/usr/bin/aarch64-linux-gnu-ld.bfd -Wl,-rpath-link,${SYSROOT}/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,${SYSROOT}/lib/aarch64-linux-gnu -no-pie"
            )
            ;;
    esac
    local build_dir="${source_dir}/build-rk3326-vulkan"
    local output_dir="${OUTPUT_DIR}/${output_name}"

    printf '=== Building PPSSPP %s (%s) ===\n' "${version}" "${base}"
    require_file "${patch_file}" "The canonical version-specific patch is required."
    prepare_source "${source_dir}" "${base}"
    apply_patch "${source_dir}" "${patch_file}"
    for extra_patch in "${extra_patches[@]}"; do
        require_file "${extra_patch}" "The PPSSPP patches are required."
        apply_patch "${source_dir}" "${extra_patch}"
    done

    # Never force checkout, reset or replace dependencies with their latest heads.
    if [ "${PPSSPP_SKIP_SUBMODULE_UPDATE:-0}" != 1 ] && \
       [ ! -f "${source_dir}/ext/glslang/glslang/Public/ShaderLang.h" ]; then
        git -C "${source_dir}" -c url.https://github.com/.insteadOf=git@github.com: \
            submodule update --init --recursive --depth 1 --jobs 4 --checkout || \
            fail "Pinned submodule initialization failed for ${source_dir}; no fallback clones attempted"
    fi
    submodule_status="$(git -C "${source_dir}" submodule status --recursive)"
    if grep -q '^[+U-]' <<< "${submodule_status}"; then
        printf 'Warning: submodule checkout differs from pinned metadata in %s (continuing with populated tree)\n' "${source_dir}"
    fi

    if [ "${version}" = modern ]; then
        require_file "${source_dir}/ext/ffmpeg-build/CMakeLists.txt" "Modern bundled FFmpeg sources are required."
        require_file "${source_dir}/ext/ffmpeg/libavcodec/avcodec.h" "Modern bundled FFmpeg sources are required."
    else
        ffmpeg_dir="${source_dir}/ffmpeg/linux/aarch64"
        actual="$(git -C "${source_dir}/ffmpeg" rev-parse HEAD)"
        [ "${actual}" = "${FFMPEG_2021_BASE}" ] || \
            fail "Legacy FFmpeg must be pinned to ${FFMPEG_2021_BASE}, found ${actual}"
        git -C "${source_dir}/ffmpeg" diff --quiet HEAD -- linux/aarch64 || \
            fail "Legacy FFmpeg prebuilt files are modified; refusing to rebuild or overwrite them"
        extra_cmake_args+=(-U 'FFmpeg_*' "-DFFMPEG_DIR:PATH=${ffmpeg_dir}")
        for component in avcodec avformat avutil swresample swscale; do
            require_file "${ffmpeg_dir}/lib/lib${component}.a" "Pinned LinuxAArch64 FFmpeg archives are required."
            require_file "${ffmpeg_dir}/include/lib${component}/${component}.h" "Pinned FFmpeg headers are required."
            # Pin each imported library as well, so a stale CMake cache cannot select a foreign FFmpeg.
            extra_cmake_args+=(
                "-DFFmpeg_LIBRARY_${component}:FILEPATH=${ffmpeg_dir}/lib/lib${component}.a"
                "-DFFmpeg_INCLUDE_${component}:PATH=${ffmpeg_dir}/include"
            )
        done
    fi
    add_gamepad_mapping "${source_dir}/assets/gamecontrollerdb.txt"

    # Preserve existing build trees, but do not reuse one from a different toolchain.
    # A re-configure rewrites the cache entry's type as UNINITIALIZED, so match on the path only.
    if [ -f "${build_dir}/CMakeCache.txt" ]; then
        grep -Eq "^CMAKE_TOOLCHAIN_FILE:[A-Z]+=${TOOLCHAIN}\$" "${build_dir}/CMakeCache.txt" || \
            fail "${build_dir} uses a different toolchain; move it aside manually before retrying"
    fi
    if [ -n "${profile}" ]; then
        mkdir -p "${build_dir}"
        xz -dc "${profile}" > "${build_dir}/ppsspp.profdata"
    fi
    cmake -S "${source_dir}" -B "${build_dir}" -G Ninja \
        "-DCMAKE_TOOLCHAIN_FILE:FILEPATH=${TOOLCHAIN}" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_CXX_STANDARD=17 \
        -DCMAKE_CXX_STANDARD_REQUIRED=ON \
        -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
        -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON \
        '-DCMAKE_INSTALL_RPATH=$ORIGIN/lib' \
        -DCMAKE_INSTALL_RPATH_USE_LINK_PATH=OFF \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DGOLD=ON \
        -DVULKAN=ON \
        -DUSING_EGL=OFF \
        -DUSING_GLES2=ON \
        -DUSE_FFMPEG=ON \
        -DUSE_SYSTEM_FFMPEG=OFF \
        -DUSE_SYSTEM_LIBPNG=OFF \
        -DUSE_VULKAN_DISPLAY_KHR=ON \
        -DUSING_X11_VULKAN=OFF \
        -DUSE_WAYLAND_WSI=OFF \
        -DUSING_FBDEV=ON \
        -DUSE_MINIUPNPC=OFF \
        -DUSING_QT_UI=OFF \
        -DUSE_DISCORD=OFF \
        -DUNITTEST=ON \
        "${extra_cmake_args[@]}"
    cmake --build "${build_dir}" --target "${binary}" "${test_target}" --parallel "${JOBS:-4}"

    require_file "${build_dir}/${binary}" "The standalone PPSSPP build did not produce its expected binary."
    [ -d "${build_dir}/assets" ] || fail "Missing built runtime assets: ${build_dir}/assets"
    mkdir -p "${output_dir}"
    # Replace only our output file, not a destination symlink's target or the build binary.
    cp -L --remove-destination -- "${build_dir}/${binary}" "${output_dir}/PPSSPPSDL"
    "${LLVM_STRIP}" "${output_dir}/PPSSPPSDL"
    # The program and the assets, nothing else: SDL3 comes from the system.
    # Include the complete generated asset tree, without submodule .git metadata.
    local pkg="${output_dir}/ppssppsdl_pkg_${base:0:7}.tar.gz"
    tar --dereference --exclude-vcs -czf "${pkg}" \
        -C "${build_dir}" assets -C "${source_dir}" LICENSE.TXT -C "${output_dir}" PPSSPPSDL
    printf '=== Done: %s ===\n' "${output_dir}"
    ls -lh "${output_dir}/PPSSPPSDL" "${pkg}"
}

# Keep versions sequential and limit each Ninja build to four jobs.
if [ "${VERSION}" = all ] || [ "${VERSION}" = modern ]; then
    build_ppsspp modern
fi
if [ "${VERSION}" = all ] || [ "${VERSION}" = 2021 ]; then
    build_ppsspp 2021
fi
printf '=== Selected PPSSPP builds complete: %s ===\n' "${VERSION}"
