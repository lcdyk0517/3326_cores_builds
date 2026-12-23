#!/bin/bash
# malisx2 for the RK3326 Mali-G31: a Mesa fork (Turnip/kbase) Vulkan driver,
# built against the 3326 SDK aarch64 sysroot so every GLIBC symbol stays <= 2.28
# (the user requires < 2.30). The 3326 port uses it because the stock blob on
# this kernel only offers GLES, while malisx2 also provides KHR_display for
# RetroArch's Vulkan video driver.
#
# Version: v0.7.3 with Mesa at the commit malisx2's meson.build pins. Both are
# fetched into ./malisx2 unless MALISX2_SRC names a prepared checkout (mesa/
# inside it). MALISX2_TAG selects another release.
#
# Host tools: clang 19+, bindgen, rustc, patchelf, python3-mako, python3-yaml and Meson
# newer than 1.7.0 (1.7.0 crashes on Mesa's Rust targets; 1.13.0 works).
#
# 3326 build fixes (scripts/malisx2/):
#   - gettid_compat.h: glibc 2.30+ headers declare gettid(); rename call sites to
#     a syscall wrapper, declare syscall() for strict-C units, and force
#     HAVE_STRUCT_TIMESPEC (Mesa's c11 shim otherwise redefines it);
#   - wsi-3326-sdk-libdrm.patch: use Mesa's local_drmIsMaster() and its own
#     drm_mode.h, as the SDK's libdrm 2.4.97 has neither drmIsMaster() nor
#     struct hdr_output_metadata;
#   - hide-extended-dynamic-state3.patch: 0.7.0 started to offer
#     VK_EXT_extended_dynamic_state3. The Azahar libretro core uses it when it is
#     listed without enabling it on the device RetroArch gets, and jumps to a
#     NULL vkCmdSetColorBlendEnableEXT. Without the extension Azahar behaves as
#     it did with 0.6.2. Drop the patch once the core is fixed;
#   - clang-cross / clang++-cross: add -L only when linking so Meson's
#     -Werror=unused-command-line-argument checks pass;
#   - Mesa 27's src/vk/mali_shader.c label-before-declaration fix (C23/GCC8).
# The built .so is patched to DT_NEEDED libgbm.so.1 if the SDK linked it by
# absolute path.
set -e

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
TAG="${MALISX2_TAG:-v0.7.3}"
SRC="${MALISX2_SRC:-}"
SDK_DIR="${SDK_DIR:-${ROOT_DIR}/rk3326-sdk-proper}"
[ -d "${SDK_DIR}" ] || SDK_DIR="${HOME}/libretro/rk3326-sdk-proper"
SYSROOT="${MALISX2_SYSROOT:-${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc}"
export MALISX2_SYSROOT="${SYSROOT}"
export MALISX2_GCC_INSTALL_DIR="${MALISX2_GCC_INSTALL_DIR:-${SDK_DIR}/gcc-aarch64-9.2/lib/gcc/aarch64-none-linux-gnu/9.2.1}"
# Binutils: the local cross-gcc14 tree, else the system cross packages.
# LD_DIR must not hold a host ld, which clang's -B would pick up.
BINUTILS="${ROOT_DIR}/cross-gcc14/usr/bin"
LD_DIR="${BINUTILS}"
if [ ! -x "${BINUTILS}/aarch64-linux-gnu-ar" ]; then
	BINUTILS=/usr/bin
	LD_DIR=/usr/aarch64-linux-gnu/bin
fi
COMPAT="${SCRIPT_DIR}/malisx2/gettid_compat.h"
OUT="${ROOT_DIR}/output/opt/malisx2"
export PKG_CONFIG_LIBDIR="${SYSROOT}/usr/lib/aarch64-linux-gnu/pkgconfig:${SYSROOT}/usr/share/pkgconfig"
export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"

if [ -z "${SRC}" ]; then
	SRC="${ROOT_DIR}/malisx2"
	[ -d "${SRC}/.git" ] || git clone https://github.com/bmdhacks/malisx2.git "${SRC}"
	git -C "${SRC}" fetch --tags origin
	git -C "${SRC}" checkout -q -f "${TAG}"
	MESA_COMMIT="$(sed -n "s/^mesa_commit = '\([0-9a-f]*\)'.*/\1/p" "${SRC}/meson.build")"
	[ -n "${MESA_COMMIT}" ] || { echo "No mesa_commit in ${SRC}/meson.build." >&2; exit 1; }
	[ -d "${SRC}/mesa/.git" ] || git init -q "${SRC}/mesa"
	git -C "${SRC}/mesa" cat-file -e "${MESA_COMMIT}^{commit}" 2>/dev/null || \
		git -C "${SRC}/mesa" fetch --depth 1 https://github.com/bmdhacks/armsx2-turnip.git "${MESA_COMMIT}"
	git -C "${SRC}/mesa" checkout -q -f "${MESA_COMMIT}"
elif [ ! -d "${SRC}" ]; then
	echo "MALISX2_SRC=${SRC} does not exist." >&2
	exit 1
fi
[ -d "${SYSROOT}/usr/include" ] || {
	echo "Missing sysroot ${SYSROOT}." >&2
	exit 1
}

# Apply a patch from scripts/malisx2 unless the tree already has it.
apply_patch() {
	git -C "$1" apply --check --reverse "${SCRIPT_DIR}/malisx2/$2" >/dev/null 2>&1 || \
		git -C "$1" apply "${SCRIPT_DIR}/malisx2/$2"
}
apply_patch "${SRC}/mesa" wsi-3326-sdk-libdrm.patch
apply_patch "${SRC}" hide-extended-dynamic-state3.patch

# The C3 fix; only when the label is followed by a declaration (the build
# otherwise fails with "a label can only be part of a statement").
if [ -f "${SRC}/src/vk/mali_shader.c" ] && \
   grep -A1 -q '^found:$' "${SRC}/src/vk/mali_shader.c"; then
	awk '/^found:$/ { print; getline n; if (n !~ /^[[:space:]]*;/) print "   ;"; print n; next } { print }' \
		"${SRC}/src/vk/mali_shader.c" > "${SRC}/src/vk/mali_shader.c.tmp"
	mv "${SRC}/src/vk/mali_shader.c.tmp" "${SRC}/src/vk/mali_shader.c"
fi

BUILD="${SRC}/build-3326c"
rm -rf "${BUILD}"

cat > "${BUILD}.cross" << EOF
[binaries]
c = ['${COMPAT%/*}/clang-cross']
cpp = ['${COMPAT%/*}/clang++-cross']
ar = '${BINUTILS}/aarch64-linux-gnu-ar'
strip = '${BINUTILS}/aarch64-linux-gnu-strip'
pkg-config = 'pkg-config'
rust = ['rustc', '--target', 'aarch64-unknown-linux-gnu']

[host_machine]
system = 'linux'
cpu_family = 'aarch64'
cpu = 'cortex-a35'
endian = 'little'

[built-in options]
c_args = ['-mcpu=cortex-a35', '-include', '${COMPAT}', '-DHAVE_STRUCT_TIMESPEC']
cpp_args = ['-mcpu=cortex-a35', '-include', '${COMPAT}', '-DHAVE_STRUCT_TIMESPEC']
c_link_args = ['-B${LD_DIR}']
cpp_link_args = ['-B${LD_DIR}']
EOF

if grep -q "option(.*'platforms'" "${SRC}/meson.options" 2>/dev/null; then
	meson setup "${BUILD}" "${SRC}" \
		--cross-file "${BUILD}.cross" \
		--buildtype release \
		-Dplatforms=display,headless \
		-Dvulkan-drivers=panfrost \
		-Dgallium-drivers= \
		-Dllvm=disabled \
		-Dglx=disabled \
		-Degl=disabled
else
	# 0.7.0+: display/headless are unconditional; poly needs host mesa_clc
	meson setup "${BUILD}" "${SRC}" \
		--cross-file "${BUILD}.cross" \
		--buildtype release \
		-Dpoly=disabled \
		-Dmeasurement=false
fi

ninja -C "${BUILD}" -j"$(nproc)" src/libvulkan_malisx2.so

mkdir -p "${OUT}"
cp "${BUILD}/src/libvulkan_malisx2.so" "${OUT}/libvulkan_malisx2.so"
"${BINUTILS}/aarch64-linux-gnu-strip" --strip-unneeded "${OUT}/libvulkan_malisx2.so"

# The SDK's libgbm was linked by absolute path; the device resolves the soname.
if "${BINUTILS}/aarch64-linux-gnu-readelf" -d "${OUT}/libvulkan_malisx2.so" | grep -q '/libgbm\.so'; then
	patchelf --replace-needed "${SYSROOT}/usr/lib/aarch64-linux-gnu/libgbm.so" \
		libgbm.so.1 "${OUT}/libvulkan_malisx2.so"
fi

cat > "${OUT}/malisx2.json" << EOF
{
  "file_format_version": "1.0.0",
  "ICD": {
    "library_path": "/opt/malisx2/libvulkan_malisx2.so",
    "api_version": "1.3.0"
  }
}
EOF

echo "malisx2 installed in ${OUT}"
