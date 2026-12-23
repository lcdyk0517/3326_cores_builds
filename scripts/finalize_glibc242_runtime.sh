#!/bin/bash
set -e
source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
RT="$(realpath -m -- "${RT:-${ROOT_DIR}/output/glibc-2.42-runtime}")"
STDCPP32_LIBRARY="${STDCPP32_LIBRARY:-${ROOT_DIR}/stdcpp32/usr/arm-linux-gnueabihf/lib/libstdc++.so.6.0.35}"
STDCPP32_LIBRARY="$(realpath -m -- "${STDCPP32_LIBRARY}")"
require_file "${STDCPP32_LIBRARY}" "Set STDCPP32_LIBRARY to the extracted armhf libstdc++.so.6.0.35 file."
cd "$RT"

# 32-bit libstdc++ as a real-file copy
cp -p "${STDCPP32_LIBRARY}" 32/lib/libstdc++.so.6

# Convert every symlink in the tree into a real copy
find . -type l | while read -r l; do
    t=$(readlink -f "$l")
    rm "$l" && cp -p "$t" "$l"
done

echo "remaining symlinks: $(find . -type l | wc -l)"
echo "--- sanity ---"
strings -a 32/lib/libc.so.6 | grep -m1 'GNU C Library'
strings -a 64/lib/libc.so.6 | grep -m1 'GNU C Library'
file 32/lib/ld-linux-armhf.so.3 | cut -d, -f1-3
file 64/lib/ld-linux-aarch64.so.1 | cut -d, -f1-3
file 32/lib/libstdc++.so.6 | cut -d, -f1-3
du -sh 32 64

cd "$RT"
tar czf ../glibc-2.42-runtime-32-64.tar.gz .
n=$(tar -tvzf ../glibc-2.42-runtime-32-64.tar.gz | grep -c '^l' || true)
echo "tarball symlinks: $n"
ls -la ../glibc-2.42-runtime-32-64.tar.gz
