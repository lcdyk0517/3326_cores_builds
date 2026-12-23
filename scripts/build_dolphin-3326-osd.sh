#!/bin/bash
# Dolphin standalone (nogui) for RK3326 with the dArkOS OSD menu and Vulkan
# DRM/KMS, ported from the RK3562 recipe (b2c2c21 + dolphin-3562-osd.patch).
# C++20 needs clang-21; links against the Debian trixie arm64 sysroot.
# LTO (thin) and PGO are on by default: the profile is the b2c2c21 RK3562 one
# (~/libretro/pgo/dolphin-b2c2c21.profdata.gz, clang-21 instr profile). Set
# DOLPHIN_LTO=0 to build without LTO, PGO_SRC= to skip PGO.
# All 3326 sources/patches/scripts live under ~/libretro.
set -e
LIB=/home/lcdyk/libretro
SRC=${DOLPHIN_SRC:-$LIB/dolphin-osd}
SYSROOT=${DOLPHIN_SYSROOT:-/home/lcdyk/ds-build/darkos-build/trixie-amd64}
OUT=${DOLPHIN_OUT:-$LIB/output/opt/dolphin-3326-osd}
JOBS=${JOBS:-4}
PGO_SRC=${PGO_SRC:-$LIB/pgo/dolphin-b2c2c21.profdata.gz}
PGO_FLAGS=()
if [ -f "$PGO_SRC" ]; then
    gunzip -c "$PGO_SRC" > "$SRC/dolphin.profdata"
    PGO_FLAGS=("-fprofile-use=$SRC/dolphin.profdata" -Wno-profile-instr-out-of-date -Wno-profile-instr-unprofiled -Wno-backend-plugin)
fi
ARCH="-mcpu=cortex-a35 -moutline-atomics -fno-plt ${PGO_FLAGS[*]}"
export PKG_CONFIG_LIBDIR="$SYSROOT/usr/lib/aarch64-linux-gnu/pkgconfig:$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig"
export PKG_CONFIG_PATH="$PKG_CONFIG_LIBDIR"
export PKG_CONFIG_SYSROOT_DIR="$SYSROOT"

cd "$SRC"
# OSD + Vulkan DRM/KMS patch (base b2c2c21).
if [ ! -f Source/Core/DolphinNoGUI/OsdMenu.cpp ]; then
    git apply "$LIB/patch/dolphin-3326-osd.patch"
fi
# RK3326 OSD input port: Select/FN hotkey, X = BTN_NORTH on the R46H pad,
# capability-based pad discovery.
if ! git apply --check --reverse "$LIB/patch/dolphin-3326-osd-input.patch" >/dev/null 2>&1; then
    git apply "$LIB/patch/dolphin-3326-osd-input.patch"
fi
# RK3326-specific ports (only the ones that apply cleanly on this base).
for p in "$LIB"/patch/dolphinsa-patch-*.patch; do
    [ -f "$p" ] || continue
    if git apply --check --reverse "$p" >/dev/null 2>&1; then
        continue
    fi
    if git apply --check "$p" >/dev/null 2>&1; then
        git apply "$p"
        echo "applied $(basename "$p")"
    else
        echo "skipped $(basename "$p") (does not apply to b2c2c21)"
    fi
done

rm -rf build
cmake -S . -B build -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$LIB/scripts/dolphin-3326-toolchain.cmake" \
    -DDOLPHIN_SYSROOT="$SYSROOT" \
    -DLIBEVDEV_INCLUDE_DIR="$SYSROOT/usr/include/libevdev-1.0" \
    -DLIBEVDEV_LIBRARY="$SYSROOT/usr/lib/aarch64-linux-gnu/libevdev.so" \
    -DCMAKE_BUILD_TYPE=Release -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config \
    -DCMAKE_C_FLAGS="$ARCH" -DCMAKE_CXX_FLAGS="$ARCH" \
    -DCMAKE_EXE_LINKER_FLAGS="-fuse-ld=lld" -DCMAKE_SHARED_LINKER_FLAGS="-fuse-ld=lld" \
    -DENABLE_HEADLESS=ON -DENABLE_EGL=ON -DENABLE_EVDEV=ON -DENABLE_TESTS=OFF \
    -DENABLE_LLVM=OFF -DENABLE_ANALYTICS=OFF -DENABLE_X11=OFF \
    -DENABLE_LTO="$([ "${DOLPHIN_LTO:-1}" = "0" ] && echo OFF || echo ON)" \
    -DENABLE_VULKAN=ON -DENABLE_QT=OFF -DENABLE_NOGUI=ON -DENABLE_ALSA=ON \
    -DENABLE_SDL=ON -DENABLE_DRM=ON -DENABLE_CUBEB=OFF -DENCODE_FRAMEDUMPS=OFF \
    -DUSE_MGBA=OFF -DUSE_UPNP=OFF -DUSE_RETRO_ACHIEVEMENTS=OFF -DUSE_DISCORD_PRESENCE=OFF \
    -DUSE_SYSTEM_FMT=OFF -DUSE_SYSTEM_GLSLANG=OFF -DUSE_SYSTEM_XXHASH=OFF -DDISTRIBUTOR=dArkOS
ninja -C build dolphin-nogui -j"$JOBS"

mkdir -p "$OUT/lib"
/usr/bin/llvm-strip-21 -o "$OUT/dolphin-emu-nogui" build/Binaries/dolphin-emu-nogui
cp -L "$SYSROOT/usr/lib/aarch64-linux-gnu/libstdc++.so.6" "$OUT/lib/"
cp -L "$SYSROOT/usr/lib/aarch64-linux-gnu/libgcc_s.so.1" "$OUT/lib/"
rm -rf "$OUT/Sys" "$OUT/defaults"
cp -a Data/Sys "$OUT/Sys"
cp -a "$LIB/scripts/dolphinsa-defaults" "$OUT/defaults"
ls -lh "$OUT/dolphin-emu-nogui"
md5sum "$OUT/dolphin-emu-nogui"
