#!/bin/bash
# Cross-build glibc 2.42 (32-bit armhf) with the Ubuntu cross GCC 14.3
# toolchain extracted in cross-gcc14/. Kernel headers from the SDK arm
# sysroot (4.19), runtime gated at --enable-kernel=4.4 for the device.
# Staged tree only - never install over the device /usr.
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
SRC_DIR="${ROOT_DIR}/glibc-2.42"
BUILD_DIR="${ROOT_DIR}/glibc-2.42-build-32"
STAGE_DIR="${ROOT_DIR}/output/glibc-2.42-stage-32"
SYSROOT="${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"
CROSS_DIR="$(realpath -m -- "${CROSS_DIR:-${ROOT_DIR}/cross-gcc14}")"

setup_glibc14_toolchain arm-linux-gnueabihf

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
    --host=arm-linux-gnueabihf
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
ls -la "${STAGE_DIR}/lib/ld-linux-armhf.so.3" || ls -la "${STAGE_DIR}"/lib/ | head
