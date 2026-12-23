#!/bin/bash
# Cross-build glibc 2.42 for the RK3326 (aarch64) device.
#
# glibc 2.42 requires GCC >= 12.1, which the GCC 8.3 SDK toolchain cannot
# satisfy, so this uses the separate ARM GNU toolchain 14.2 (aarch64).
# Kernel headers come from the SDK sysroot (4.19) and --enable-kernel=4.4
# keeps the runtime compatible with the device's 4.4 kernel.
#
# Output is a STAGED tree only: never install it over the device /usr.
# Deploy to /opt/glibc-2.42 and run binaries through the bundled loader:
#   /opt/glibc-2.42/lib/ld-linux-aarch64.so.1 --library-path \
#     /opt/glibc-2.42/lib:/lib/aarch64-linux-gnu:/usr/lib/aarch64-linux-gnu \
#     ./some-binary
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
SRC_DIR="${ROOT_DIR}/glibc-2.42"
BUILD_DIR="${ROOT_DIR}/glibc-2.42-build"
STAGE_DIR="${ROOT_DIR}/output/glibc-2.42-stage"
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
# Debian cross GCC 14.3 extracted from Ubuntu packages (glibc 2.42 needs
# GCC >= 12.1, which the GCC 8.3 SDK toolchain cannot satisfy)
CROSS_DIR="$(realpath -m -- "${CROSS_DIR:-${ROOT_DIR}/cross-gcc14}")"

setup_glibc14_toolchain aarch64-linux-gnu

if [ ! -d "${SRC_DIR}" ]; then
    git clone --depth 1 --branch glibc-2.42 \
        https://github.com/bminor/glibc.git "${SRC_DIR}"
fi

mkdir -p "${BUILD_DIR}"
cd "${BUILD_DIR}"

# nscd SELinux support is not wanted in this isolated runtime. Left to autodetection
# it depends on what the host happens to have (libselinux found, libcap headers not).
CONFIGURE_ARGS=(
    --prefix=/usr
    --host=aarch64-linux-gnu
    --build=x86_64-linux-gnu
    --with-headers="${SYSROOT}/usr/include"
    --enable-kernel=4.4
    --disable-werror
    --disable-profile
    --without-selinux
    libc_cv_slibdir=/lib
    libc_cv_rtlddir=/lib
)
# Reconfigure from scratch when the arguments change; a leftover build directory
# would otherwise keep the old configuration (and its failures) forever.
CONFIGURE_STAMP="$(printf '%s\n' "${CC}" "${CONFIGURE_ARGS[@]}")"
if [ ! -f config.status ] || [ "$(cat .configure-args 2>/dev/null)" != "${CONFIGURE_STAMP}" ]; then
    find . -mindepth 1 -delete
    ../glibc-2.42/configure "${CONFIGURE_ARGS[@]}"
    printf '%s\n' "${CONFIGURE_STAMP}" > .configure-args
fi

make -j"$(nproc)"

rm -rf "${STAGE_DIR}"
make install DESTDIR="${STAGE_DIR}"

echo "=== staged at ${STAGE_DIR} ==="
ls -la "${STAGE_DIR}/lib/ld-linux-aarch64.so.1" || ls -la "${STAGE_DIR}"/lib/ | head
