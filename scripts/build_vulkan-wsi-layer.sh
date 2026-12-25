#!/bin/bash
# Arm's Vulkan window system integration layer (gitlab.freedesktop.org/mesa/
# vulkan-wsi-layer) for libmali g29p1 on the 5.10 kernel, arm64 and armhf.
# Backends: VK_KHR_display (KMS) and VK_KHR_wayland_surface. It replaces the
# JeffyCN libmali-next build, which has no KMS backend.
#
# Cross-built with the RK3326 SDK sysroots and GCC 14 (C++20): the SDK's
# GCC 8.3 is too old for the layer. The SDK's Wayland headers/libs (1.16) are
# also too old for the current wayland-protocols, so the SDK's own
# wayland-scanner 1.16 is run through qemu-aarch64-static and the layer links
# against the 1.16 client ABI that the dArkOS image's newer libwayland still
# provides. libdrm 2.4.97 compatibility comes from
# patch/vulkan-wsi-layer-0006-sdk-build.patch.
#
# For dArkOS (Debian 13) on the 5.10 kernel only: the SDK sysroot is glibc 2.28
# but the layer uses symbols only in newer libc (the image has glibc 2.41).
#
# Needs the host packages wayland-protocols and qemu-user-static; no Docker.
#
# Output: output/vulkan-wsi-layer/{64,32}/libVkLayer_window_system_integration.so
# and VkLayer_window_system_integration.json, one manifest for both.
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
WORK_DIR="${ROOT_DIR}/vulkan-wsi-layer"
OUTPUT_DIR="${ROOT_DIR}/output/vulkan-wsi-layer"
CROSS_DIR="${CROSS_DIR:-${ROOT_DIR}/cross-gcc14}"
WAYLAND_PROTOCOLS_DIR="${WAYLAND_PROTOCOLS_DIR:-/usr/share/wayland-protocols}"
JOBS="${JOBS:-$(nproc)}"

LAYER_URL="https://gitlab.freedesktop.org/mesa/vulkan-wsi-layer.git"
LAYER_COMMIT="56e7a91f04f4e922a7869119b256770a07524518"       # main, 2026-10-29
HEADERS_URL="https://github.com/KhronosGroup/Vulkan-Headers.git"
HEADERS_COMMIT="438f1a2a694b64e21464d70a881bf05bfbe89d88"     # v1.4.366 (VK_EXT_present_timing)

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

find_tool() {
    local name="$1" path
    if [ -x "${CROSS_DIR}/usr/bin/${name}" ]; then
        echo "${CROSS_DIR}/usr/bin/${name}"
        return 0
    fi
    path="$(command -v "${name}" 2>/dev/null)" || return 1
    echo "${path}"
}

require_sdk
[ -d "${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc" ] || \
    fail "Missing aarch64 SDK sysroot: ${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
[ -d "${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc" ] || \
    fail "Missing armhf SDK sysroot: ${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"
for tool in git cmake ninja pkg-config python3; do
    command -v "${tool}" >/dev/null || fail "Missing build tool: ${tool}"
done
QEMU="$(command -v qemu-aarch64-static || command -v qemu-aarch64 || true)"
[ -n "${QEMU}" ] || fail "qemu-aarch64-static is needed to run the SDK's wayland-scanner (install qemu-user-static)."
require_file "${WAYLAND_PROTOCOLS_DIR}/unstable/linux-dmabuf/linux-dmabuf-unstable-v1.xml" \
    "Install wayland-protocols (expected in ${WAYLAND_PROTOCOLS_DIR})."

fetch_pinned() {
    local directory="$1" url="$2" commit="$3"
    if [ ! -d "${directory}/.git" ]; then
        mkdir -p "${directory}"
        git -C "${directory}" init -q
        git -C "${directory}" remote add origin "${url}"
    fi
    if [ "$(git -C "${directory}" rev-parse HEAD 2>/dev/null)" != "${commit}" ]; then
        git -C "${directory}" fetch -q --depth 1 origin "${commit}"
    fi
    git -C "${directory}" checkout -q -f "${commit}"
    git -C "${directory}" clean -fdxq
}

fetch_pinned "${WORK_DIR}/src" "${LAYER_URL}" "${LAYER_COMMIT}"
fetch_pinned "${WORK_DIR}/vulkan-headers" "${HEADERS_URL}" "${HEADERS_COMMIT}"
for patch in "${ROOT_DIR}"/patch/vulkan-wsi-layer-*.patch; do
    echo "=== Applying $(basename "${patch}") ==="
    git -C "${WORK_DIR}/src" apply "${patch}"
done

# The SDK's Wayland is 1.16, older than the wayland-protocols XML used here.
# Run the SDK's matching wayland-scanner through qemu so the generated code
# uses the old client ABI the SDK headers/libs provide (and the device's newer
# libwayland still supports).
SDK_AARCH64_SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
SCANNER="${WORK_DIR}/wayland-scanner-1.16"
cat > "${SCANNER}" <<EOF
#!/bin/sh
exec "${QEMU}" -L "${SDK_AARCH64_SYSROOT}" "${SDK_AARCH64_SYSROOT}/usr/bin/wayland-scanner" "\$@"
EOF
chmod +x "${SCANNER}"

# The SDK's kernel headers predate linux/dma-heap.h; stage it for wsialloc.
if [ -f "${SDK_AARCH64_SYSROOT}/usr/include/linux/dma-heap.h" ]; then
    KERNEL_HEADER_DIR="${SDK_AARCH64_SYSROOT}/usr/include"
else
    require_file /usr/include/linux/dma-heap.h \
        "Install linux-libc-dev (needs linux/dma-heap.h)."
    mkdir -p "${WORK_DIR}/kernel-headers/linux"
    cp /usr/include/linux/dma-heap.h "${WORK_DIR}/kernel-headers/linux/dma-heap.h"
    KERNEL_HEADER_DIR="${WORK_DIR}/kernel-headers"
fi

rm -rf "${OUTPUT_DIR}"
mkdir -p "${OUTPUT_DIR}"

build_arch() {
    local triplet="$1" processor="$2" bits="$3" extra_flags="$4" sysroot="$5"
    local gcc gxx gcc_ar gcc_ranlib strip libstdcxx libstdcxx_dir toolchain build
    gcc="$(find_tool "${triplet}-gcc-14")" || fail "Missing GCC 14 cross compiler: ${triplet}-gcc-14 (or ${CROSS_DIR})"
    gxx="$(find_tool "${triplet}-g++-14")" || fail "Missing GCC 14 cross compiler: ${triplet}-g++-14 (or ${CROSS_DIR})"
    gcc_ar="$(find_tool "${triplet}-gcc-ar-14" || find_tool "${triplet}-gcc-ar")" || fail "Missing GCC 14 tool: ${triplet}-gcc-ar-14"
    gcc_ranlib="$(find_tool "${triplet}-gcc-ranlib-14" || find_tool "${triplet}-gcc-ranlib")" || fail "Missing GCC 14 tool: ${triplet}-gcc-ranlib-14"
    strip="$(find_tool "${triplet}-strip")" || fail "Missing cross tool: ${triplet}-strip"
    libstdcxx="$("${gxx}" -print-file-name=libstdc++.so)"
    [ -f "${libstdcxx}" ] || fail "Missing GCC 14 libstdc++ for ${triplet}"
    libstdcxx_dir="$(dirname "${libstdcxx}")"

    toolchain="${WORK_DIR}/toolchain-${bits}.cmake"
    cat > "${toolchain}" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR ${processor})
set(CMAKE_C_COMPILER "${gcc}")
set(CMAKE_CXX_COMPILER "${gxx}")
set(CMAKE_AR "${gcc_ar}")
set(CMAKE_RANLIB "${gcc_ranlib}")
set(CMAKE_SYSROOT "${sysroot}")
set(CMAKE_FIND_ROOT_PATH "${sysroot}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF

    build="${WORK_DIR}/build-${bits}"
    rm -rf "${build}"
    # RK3326: Cortex-A35. Release adds -O3, INTERPROCEDURAL_OPTIMIZATION adds LTO.
    # -Wno-error: wsialloc_helpers.c hits a GCC false positive (maybe-uninitialized)
    # and, on 32-bit, a uint64_t-to-size_t narrowing of buffer sizes far below 4 GiB.
    # -z now: should a system lack a symbol, the Vulkan loader skips the layer at
    # load time instead of the app crashing later.
    # WSI_ALLOW_UNDEFINED: the SDK sysroot has glibc 2.28, while GCC 14's
    # libstdc++ headers reference __libc_single_threaded/pthread_cond_clockwait
    # from glibc 2.30/2.32; the dArkOS image provides them at runtime.
    (
        export PKG_CONFIG_LIBDIR="${sysroot}/usr/lib/${triplet}/pkgconfig:${sysroot}/usr/share/pkgconfig"
        export PKG_CONFIG_PATH="${PKG_CONFIG_LIBDIR}"
        export PKG_CONFIG_SYSROOT_DIR="${sysroot}"
        cmake -S "${WORK_DIR}/src" -B "${build}" -G Ninja \
            -DCMAKE_TOOLCHAIN_FILE="${toolchain}" \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON \
            -DWSI_ALLOW_UNDEFINED=ON \
            -DCMAKE_C_FLAGS="-mcpu=cortex-a35 -mtune=cortex-a35 -fno-plt ${extra_flags} -Wno-error=maybe-uninitialized -Wno-error=conversion" \
            -DCMAKE_CXX_FLAGS="-mcpu=cortex-a35 -mtune=cortex-a35 -fno-plt ${extra_flags} -Wno-error=maybe-uninitialized -Wno-error=conversion" \
            -DCMAKE_SHARED_LINKER_FLAGS="-L${libstdcxx_dir} -Wl,-z,now -Wl,-O1 -Wl,--as-needed -Wl,--gc-sections" \
            -DVULKAN_CXX_INCLUDE="${WORK_DIR}/vulkan-headers/include" \
            -DBUILD_WSI_DISPLAY=ON -DBUILD_WSI_WAYLAND=ON -DBUILD_WSI_HEADLESS=OFF \
            -DSELECT_EXTERNAL_ALLOCATOR=dma_buf_heaps -DWSIALLOC_MEMORY_HEAP_NAME=system \
            -DKERNEL_HEADER_DIR="${KERNEL_HEADER_DIR}" \
            -DWAYLAND_PROTOCOLS_DIR="${WAYLAND_PROTOCOLS_DIR}" \
            -DWAYLAND_SCANNER_EXEC="${SCANNER}"
        cmake --build "${build}" -j"${JOBS}"
    )
    mkdir -p "${OUTPUT_DIR}/${bits}"
    "${strip}" --strip-unneeded -o "${OUTPUT_DIR}/${bits}/libVkLayer_window_system_integration.so" \
        "${build}/libVkLayer_window_system_integration.so"
}

build_arch aarch64-linux-gnu aarch64 64 "" \
    "${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
build_arch arm-linux-gnueabihf arm 32 "-mfpu=neon-fp-armv8 -mfloat-abi=hard" \
    "${SDK_DIR}/gcc-arm/arm-linux-gnueabihf/libc"

# The loader resolves the bare library name through each architecture's own
# library path, so one manifest serves both.
python3 - "${WORK_DIR}/build-64/VkLayer_window_system_integration.json" \
    "${OUTPUT_DIR}/VkLayer_window_system_integration.json" <<'EOF'
import json, sys
manifest = json.load(open(sys.argv[1]))
manifest.pop("$schema", None)
manifest["layer"]["library_path"] = "libVkLayer_window_system_integration.so"
# Debian 13's Vulkan loader (1.4.309) lists every extension named here, but fails
# vkCreateInstance for instance extensions it does not know. An app that enables
# all it finds (ARMSX2) then cannot start. The EXT variants stay.
for kind, name in (("instance_extensions", "VK_KHR_surface_maintenance1"),
                   ("device_extensions", "VK_KHR_swapchain_maintenance1")):
    entries = manifest["layer"][kind]
    kept = [entry for entry in entries if entry["name"] != name]
    assert len(kept) == len(entries) - 1, name
    manifest["layer"][kind] = kept
with open(sys.argv[2], "w") as out:
    json.dump(manifest, out, indent=4)
    out.write("\n")
EOF

echo "=== Output in ${OUTPUT_DIR} ==="
find "${OUTPUT_DIR}" -type f | sort
