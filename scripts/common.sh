#!/bin/bash
# Shared checkout and SDK discovery. Source this before changing directory.
ROOT_DIR="$(cd -- "${1:-$(dirname -- "${BASH_SOURCE[0]}")/..}" && pwd)"
SDK_DIR="$(realpath -m -- "${SDK_DIR:-${ROOT_DIR}/rk3326-sdk-proper}")"
export SDK_DIR

# The SDK's cmake-toolchain.cmake asks for CMake 3.5 compatibility, which every
# configure step (and its compiler checks) warns about. Silence that for all
# recipes; the SDK file is outside this repository.
cmake() {
    case "${1:-}" in
        --build|--install|--open|-E|-P|--version|--help*) command cmake "$@" ;;
        *) command cmake -Wno-deprecated "$@" ;;
    esac
}
export -f cmake

require_file() {
    if [ ! -f "$1" ]; then
        printf 'Error: missing %s\n%s\n' "$1" "$2" >&2
        exit 1
    fi
}

require_sdk() {
    require_file "${SDK_DIR}/environment-setup" \
        "Extract the RK3326 SDK to ${ROOT_DIR}/rk3326-sdk-proper, or set SDK_DIR to its location."
}
# Keep Rust host build tools native; configure only the AArch64 target linker.
setup_rust_aarch64() {
    require_sdk
    if ! command -v cargo >/dev/null || ! command -v rustc >/dev/null; then
        echo "Error: Rust tools missing. Install rustup, then run:" >&2
        echo "  rustup default stable" >&2
        echo "  rustup target add aarch64-unknown-linux-gnu" >&2
        exit 1
    fi
    local target_libdir
    target_libdir="$(rustc --print target-libdir --target aarch64-unknown-linux-gnu)"
    if ! compgen -G "${target_libdir}/libstd-*.rlib" >/dev/null; then
        echo "Error: Rust AArch64 standard library missing. Run:" >&2
        echo "  rustup target add aarch64-unknown-linux-gnu" >&2
        exit 1
    fi
    export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER="${CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/rust-linker-aarch64.sh}"
}

# ccache for the SDK cross compilers. A directory of small wrapper scripts, one
# per compiler, stands in for the real binaries and runs them through ccache by
# absolute path. (Symlinks to ccache would break when a project also enables
# ccache itself as a compiler launcher, as PPSSPP's CMake does: the outer ccache
# then looks the compiler up by name in PATH and can pick a different one.)
# CC/CXX stay single paths, so recipes and cmake toolchain files can use them as
# before. Disable with USE_CCACHE=0.
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-20G}"
CCACHE_SHIM_DIR="${ROOT_DIR}/.ccache-bin"
SDK_COMPILER_DIRS=("${SDK_DIR}/gcc-aarch64/bin" "${SDK_DIR}/gcc-arm/bin" "${SDK_DIR}/gcc-aarch64-9.2/bin")

setup_ccache() {
    CCACHE_ACTIVE=0
    [ "${USE_CCACHE:-1}" = "0" ] && return 0
    local ccache_bin dir compiler shim wrapper
    ccache_bin="$(command -v ccache)" || return 0
    [ -d "${SDK_DIR}/gcc-aarch64/bin" ] || return 0
    mkdir -p "${CCACHE_SHIM_DIR}"
    for dir in "${SDK_COMPILER_DIRS[@]}"; do
        for compiler in "${dir}"/*-gcc "${dir}"/*-g++ "${dir}"/*-cc "${dir}"/*-c++; do
            [ -e "${compiler}" ] || continue
            shim="${CCACHE_SHIM_DIR}/$(basename "${compiler}")"
            wrapper="$(printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "${ccache_bin}" "${compiler}")"
            # Leave a current wrapper alone; replace anything else (an old stand-in
            # may be a symlink to the ccache binary) via a rename, never in place.
            if [ -L "${shim}" ] || [ ! -f "${shim}" ] || [ "$(cat "${shim}")" != "${wrapper}" ]; then
                printf '%s\n' "${wrapper}" > "${shim}.tmp.$$"
                chmod +x "${shim}.tmp.$$"
                mv -f "${shim}.tmp.$$" "${shim}"
            fi
        done
    done
    CCACHE_ACTIVE=1
}

# Path of an SDK compiler by name: the ccache stand-in when ccache is active.
sdk_compiler() {
    local name="$1" dir
    if [ "${CCACHE_ACTIVE}" = "1" ] && [ -e "${CCACHE_SHIM_DIR}/${name}" ]; then
        echo "${CCACHE_SHIM_DIR}/${name}"
        return 0
    fi
    for dir in "${SDK_COMPILER_DIRS[@]}"; do
        [ -e "${dir}/${name}" ] && { echo "${dir}/${name}"; return 0; }
    done
    echo "${name}"
}
setup_ccache

# For recipes that set their own flags instead of keeping environment-setup's.
# GCC needs -B (not just -L) to find relocated multiarch startup objects.
setup_sdk_link_flags() {
    local sysroot="$1" triplet="$2"
    local libdir="${sysroot}/usr/lib/${triplet}"
    require_file "${libdir}/crti.o" "The SDK must contain ${triplet} C runtime startup objects."
    export LDFLAGS="--sysroot=${sysroot} -B${libdir}/ -L${libdir} -L${sysroot}/usr/lib -L${sysroot}/lib/${triplet}"
}

# Keep SDK files untouched while correcting the relocated startup-file search
# and the SDK setup's aarch64-only library/pkg-config paths for ARM32 builds.
setup_sdk_environment() {
    source "${SDK_DIR}/environment-setup" "$@"
    export CC="$(sdk_compiler "$(basename "${CC}")")" CXX="$(sdk_compiler "$(basename "${CXX}")")"
    local multiarch=aarch64-linux-gnu
    if [ "${SDK_ARCH}" = "arm" ]; then
        multiarch=arm-linux-gnueabihf
    fi
    export SDK_MULTIARCH="${multiarch}"
    setup_sdk_link_flags "${SDKTARGETSYSROOT}" "${multiarch}"
    export LDFLAGS="${LDFLAGS} -lstdc++"
    export CFLAGS="${CFLAGS} -B${SDKTARGETSYSROOT}/usr/lib/${multiarch}/"
    export CXXFLAGS="${CXXFLAGS} -B${SDKTARGETSYSROOT}/usr/lib/${multiarch}/"
    export PKG_CONFIG="$(command -v pkg-config)"
    export PKG_CONFIG_LIBDIR="${SDKTARGETSYSROOT}/usr/lib/${multiarch}/pkgconfig:${SDKTARGETSYSROOT}/usr/lib/pkgconfig:${SDKTARGETSYSROOT}/usr/share/pkgconfig"
    export PKG_CONFIG_PATH="${PKG_CONFIG_LIBDIR}"
}

# glibc 2.42 requires newer GCC than the emulator SDK. Accept an extracted
# cross-gcc14 tree or Debian's system cross-compiler packages.
setup_glibc14_toolchain() {
    local triplet="$1"
    if [ -x "${CROSS_DIR}/usr/bin/${triplet}-gcc-14" ]; then
        export PATH="${CROSS_DIR}/usr/bin:${PATH}"
        export LD_LIBRARY_PATH="${CROSS_DIR}/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        export CC="${triplet}-gcc-14 --sysroot=${CROSS_DIR}"
        export CXX="${triplet}-g++-14 --sysroot=${CROSS_DIR}"
    else
        if ! command -v "${triplet}-gcc-14" >/dev/null || ! command -v "${triplet}-g++-14" >/dev/null; then
            echo "Error: missing GCC 14 cross-toolchain. Install it yourself with:" >&2
            echo "  sudo apt install gcc-14-${triplet} g++-14-${triplet}" >&2
            exit 1
        fi
        export CC="${triplet}-gcc-14"
        export CXX="${triplet}-g++-14"
    fi
}

ensure_git_source() {
    local directory="$1" url="$2" ref="$3"
    if [ ! -d "${directory}" ]; then
        git clone --depth 1 --branch "${ref}" "${url}" "${directory}"
    fi
    if [ "${4:-}" = "recursive" ] && [ -e "${directory}/.git" ]; then
        git -C "${directory}" submodule update --init --recursive --depth 1
    fi
}

# Plugins can be built directly or before the core in the all-build ordering.
ensure_mupen_api() {
    if [ ! -f "${CORE_DIR}/src/api/m64p_types.h" ]; then
        git clone --depth 1 https://github.com/mupen64plus/mupen64plus-core.git "${CORE_DIR}"
    fi
}
