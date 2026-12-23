#!/bin/bash
# Mednafen 1.32.1 (sydarn CHD fork) for RK3326 (r50h) on ArkOS, adapted from
# ROCKNIX's mednafen package.mk (PKG_VERSION=1.32.1, sha256 verified at
# download time).
#
# ArkOS-specific deltas vs the ROCKNIX recipe:
#  - External libFLAC disabled (--without-libflac): CHD audio uses the
#    vendored dr_flac in src/libchdr; external FLAC only adds ".flac as CD
#    image track" support and the sysroot has no FLAC headers
#  - zstd is vendored by the fork (src/zstd), nothing external needed
#  - RK3326 module trims kept from the recipe: no apple2/sasplay/ssfplay,
#    no accuracy snes/ss/psx (snes-faust, the fast SNES core, stays)
#  - autogen.sh run like the recipe ("need to update automake files"),
#    with fallback to the shipped configure if host autotools balk
set -eE

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
SRC_DIR="${ROOT_DIR}/mednafen-1.32.1-chd"
STAGE_DIR="${ROOT_DIR}/output/mednafen-stage"
require_sdk

if [ ! -d "${SRC_DIR}" ]; then
    archive="${ROOT_DIR}/mednafen-1.32.1-chd.tar.gz"
    curl -fL --retry 3 -o "${archive}" \
        https://github.com/sydarn/mednafen/archive/refs/tags/1.32.1-chd.tar.gz
    printf '%s  %s\n' \
        00cdcf02e83072d1d0e861b61e86d1d12eac18accc03cfa161e84bd3744b0137 \
        "${archive}" | sha256sum -c -
    tar -xzf "${archive}" -C "${ROOT_DIR}"
fi

setup_sdk_environment aarch64
SYSROOT="${SDK_DIR}/gcc-aarch64/aarch64-linux-gnu/libc"
export PKG_CONFIG_LIBDIR="${SYSROOT}/usr/lib/aarch64-linux-gnu/pkgconfig:${SYSROOT}/usr/share/pkgconfig"
export PKG_CONFIG_SYSROOT_DIR="${SYSROOT}"

# AM_PATH_SDL2 drives a sdl2-config script (--version/--cflags/--libs);
# the SDK ships none, so hand it a wrapper pointing at the sysroot SDL2.
SDL2_CONFIG="${ROOT_DIR}/mednafen-sdl2-config"
cat > "${SDL2_CONFIG}" <<EOF
#!/bin/sh
case "\$1" in
  --version|--modversion) echo "2.0.9" ;;
  --cflags) echo "--sysroot=${SYSROOT} -I${SYSROOT}/usr/include/SDL2 -D_REENTRANT" ;;
  --libs)   echo "--sysroot=${SYSROOT} -L${SYSROOT}/usr/lib/aarch64-linux-gnu -lSDL2" ;;
  *) echo "" ;;
esac
EOF
chmod +x "${SDL2_CONFIG}"
export SDL2_CONFIG

# Perf flags from the recipe (GCC 8.3 accepts both). -ffat-lto-objects is
# added because this SDK's old binutils cannot link LTO bytecode held in
# static archives (the module convenience libs land there and the final
# link dies with "hidden symbol isn't defined / bad value"); fat objects
# carry plain machine code alongside the LTO sections so plain ar/ld work.
export CFLAGS="${CFLAGS:-} -O2 -flto -fipa-pta -ffat-lto-objects"
export CXXFLAGS="${CXXFLAGS:-} -O2 -flto -fipa-pta -ffat-lto-objects"
export LDFLAGS="${LDFLAGS:-} -flto -fipa-pta"

# Recipe's module trims (the "unsupported modules" trio + the RK3326 tier)
DISABLED_MODULES="--disable-apple2 --disable-sasplay --disable-ssfplay \
                  --disable-snes --disable-ss --disable-psx"

cd "${SRC_DIR}"
# Flag changes don't invalidate automake's objects: wipe the previous
# (bad, non-fat) ones before rebuilding.
make distclean >/dev/null 2>&1 || true
# The fork's generated automake files are stale relative to its sources
# (libchdr/zstd wiring), same reason the recipe re-runs autogen.
PATH="/usr/bin:/bin:${PATH}" sh autogen.sh || echo "WARNING: autogen.sh failed, falling back to shipped configure"

./configure \
  --prefix=/usr \
  --host=aarch64-linux-gnu \
  --disable-sdltest --disable-alsatest --disable-nls \
  --without-libflac \
  ${DISABLED_MODULES}

make -j"$(nproc)"

rm -rf "${STAGE_DIR}"
make install DESTDIR="${STAGE_DIR}"

echo "=== staged at ${STAGE_DIR} ==="
ls -la "${STAGE_DIR}/usr/bin/mednafen"
