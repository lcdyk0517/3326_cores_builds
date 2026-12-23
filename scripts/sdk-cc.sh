#!/bin/bash
set -e
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" ""
require_sdk
setup_sdk_environment "${SDK_ARCH:-aarch64}" "${SDK_GCC_VER:-}" >/dev/null
# Old libtool versions strip -B from flags; inject it after their processing.
exec "${CC}" --sysroot="${SDKTARGETSYSROOT}" \
    -B"${SDKTARGETSYSROOT}/usr/lib/${SDK_MULTIARCH}/" \
    -L"${SDKTARGETSYSROOT}/usr/lib/${SDK_MULTIARCH}" \
    -L"${SDKTARGETSYSROOT}/lib/${SDK_MULTIARCH}" "$@"
