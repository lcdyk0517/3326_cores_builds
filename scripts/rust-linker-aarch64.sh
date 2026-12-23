#!/bin/bash
set -e
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" ""
require_sdk
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
# Avoid the SDK's absolute libutil.so symlink escaping to host cross libraries.
link_args=()
for arg in "$@"; do
    if [ "${arg}" = -lutil ]; then
        link_args+=("${SYSROOT}/usr/lib/aarch64-linux-gnu/libutil.so.1")
    elif [ "${arg}" = -ldbus-1 ]; then
        link_args+=("${SYSROOT}/usr/lib/aarch64-linux-gnu/libdbus-1.so.3")
    else
        link_args+=("${arg}")
    fi
done
# Use real multiarch startup files instead of relocated SDK symlinks.
exec "${SDK_DIR}/gcc-aarch64/bin/aarch64-linux-gnu-gcc" \
    --sysroot="${SYSROOT}" -B"${SYSROOT}/usr/lib/aarch64-linux-gnu/" \
    -L"${SYSROOT}/usr/lib/aarch64-linux-gnu" \
    -L"${SYSROOT}/lib/aarch64-linux-gnu" "${link_args[@]}"
