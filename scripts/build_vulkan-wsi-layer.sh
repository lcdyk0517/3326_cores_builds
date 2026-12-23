#!/bin/bash
# Arm's Vulkan window system integration layer (gitlab.freedesktop.org/mesa/
# vulkan-wsi-layer) for libmali g29p1 on the 5.10 kernel, arm64 and armhf.
# Backends: VK_KHR_display (KMS) and VK_KHR_wayland_surface. It replaces the
# JeffyCN libmali-next build, which has no KMS backend.
#
# For dArkOS (Debian 13) only: cross-built in a Debian 13 container, against the
# libraries the image runs. Needs Docker, not the SDK.
#
# Output: output/vulkan-wsi-layer/{64,32}/libVkLayer_window_system_integration.so
# and VkLayer_window_system_integration.json, one manifest for both.
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
WORK_DIR="${ROOT_DIR}/vulkan-wsi-layer"
OUTPUT_DIR="${ROOT_DIR}/output/vulkan-wsi-layer"
IMAGE="arkos4clone-wsi-layer-trixie"

LAYER_URL="https://gitlab.freedesktop.org/mesa/vulkan-wsi-layer.git"
LAYER_COMMIT="56e7a91f04f4e922a7869119b256770a07524518"       # main, 2026-10-29
HEADERS_URL="https://github.com/KhronosGroup/Vulkan-Headers.git"
HEADERS_COMMIT="438f1a2a694b64e21464d70a881bf05bfbe89d88"     # v1.4.366 (VK_EXT_present_timing)

if ! command -v docker >/dev/null; then
    echo "Error: Docker is needed for the Debian 13 build environment." >&2
    exit 1
fi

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

docker build -t "${IMAGE}" - <<'EOF'
FROM debian:trixie-slim
RUN dpkg --add-architecture arm64 && dpkg --add-architecture armhf && \
    apt-get update && apt-get install -y --no-install-recommends \
        cmake make pkgconf libwayland-bin wayland-protocols \
        g++-aarch64-linux-gnu libdrm-dev:arm64 libwayland-dev:arm64 \
        g++-arm-linux-gnueabihf libdrm-dev:armhf libwayland-dev:armhf && \
    rm -rf /var/lib/apt/lists/*
EOF

rm -rf "${OUTPUT_DIR}"
mkdir -p "${OUTPUT_DIR}"
docker run --rm -i --user "$(id -u):$(id -g)" \
    -v "${WORK_DIR}:/work" -v "${OUTPUT_DIR}:/output" "${IMAGE}" bash -eE <<'EOF'
# wsialloc_helpers.c: a GCC false positive (maybe-uninitialized) and, on 32-bit, a
# uint64_t-to-size_t narrowing of buffer sizes far below 4 GiB.
WARNINGS="-Wno-error=maybe-uninitialized -Wno-error=conversion"
build_arch() {
    local triplet="$1" processor="$2" bits="$3" build="/work/build-$3"
    # RK3326: Cortex-A35. Release adds -O3, INTERPROCEDURAL_OPTIMIZATION adds LTO.
    export CFLAGS="${WARNINGS} -mcpu=cortex-a35 -mtune=cortex-a35 -fno-plt $4"
    export CXXFLAGS="${CFLAGS}"
    rm -rf "${build}"
    # -z now: should a system lack a symbol, the Vulkan loader skips the layer at
    # load time instead of the app crashing later.
    PKG_CONFIG_LIBDIR="/usr/lib/${triplet}/pkgconfig:/usr/share/pkgconfig" \
    cmake -S /work/src -B "${build}" \
        -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR="${processor}" \
        -DCMAKE_C_COMPILER="${triplet}-gcc" -DCMAKE_CXX_COMPILER="${triplet}-g++" \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON \
        -DCMAKE_POLICY_DEFAULT_CMP0069=NEW \
        -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-z,now -Wl,-O1 -Wl,--as-needed -Wl,--gc-sections" \
        -DVULKAN_CXX_INCLUDE=/work/vulkan-headers/include \
        -DBUILD_WSI_DISPLAY=ON -DBUILD_WSI_WAYLAND=ON -DBUILD_WSI_HEADLESS=OFF \
        -DSELECT_EXTERNAL_ALLOCATOR=dma_buf_heaps -DWSIALLOC_MEMORY_HEAP_NAME=system \
        -DKERNEL_HEADER_DIR=/usr/include
    make -C "${build}" -j"$(nproc)"
    mkdir -p "/output/${bits}"
    "${triplet}-strip" --strip-unneeded -o "/output/${bits}/libVkLayer_window_system_integration.so" \
        "${build}/libVkLayer_window_system_integration.so"
}
build_arch aarch64-linux-gnu aarch64 64 ""
build_arch arm-linux-gnueabihf arm 32 "-mfpu=neon-fp-armv8 -mfloat-abi=hard"
EOF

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
