#!/bin/bash
# Reproducible J2ME/phoneME build for RK3326:
#   aarch64 launcher/SDL frontend, ARM32 JIT phoneME VM, Mali GBM GPU 3D,
#   glibc <= 2.27 frontend (ArkOS < 2.30 compatible).
#
# Source: ~/libretro/j2me-native (aweigit/j2me-native commit 2f38177)
#   + patch/phoneme-3326.patch (Y config / Select help / X refresh,
#     Select+Start exit, ES language + /roms/j2me games dir)
# Host tools are prepared automatically by this script (Docker Ubuntu 20.04 +
# upstream bootstrap: armhf GCC9, i386 host libs, Zulu JDK7, libisl22).
# Output: dist/phoneME-brick-jit-3326.tar.gz
set -euo pipefail
LIB=${LIB:-/home/lcdyk/libretro}
SRC=${J2ME_SRC:-$LIB/j2me-native}
SDK=${RK3326_SDK:-$LIB/rk3326-sdk-proper}
SDKLIBC=$SDK/gcc-aarch64/aarch64-linux-gnu/libc
SDKCC=$SDK/gcc-aarch64/bin/aarch64-linux-gnu-gcc
SDKCXX=$SDK/gcc-aarch64/bin/aarch64-linux-gnu-g++
IMAGE=${J2ME_BUILDER_IMAGE:-j2me-3326-builder}
JOBS=${JOBS:-4}
ARKOS=${ARKOS_DIR:-$LIB/../arkos4clone}
MALI=${MALI_LIB:-$ARKOS/rootfs/dArkOS/usr/lib/aarch64-linux-gnu/mali/libmali-bifrost-g31-g29p1.so}
PATCH=$LIB/patch/phoneme-3326.patch
DEPS=$SRC/build/j2me-3326-deps

[ -d "$SRC" ] || { echo "missing source: $SRC" >&2; exit 1; }
[ -f "$PATCH" ] || { echo "missing patch: $PATCH" >&2; exit 1; }
[ -f "$MALI" ] || { echo "missing Mali GBM library: $MALI (set MALI_LIB)" >&2; exit 1; }
command -v docker >/dev/null || { echo "docker required" >&2; exit 1; }
# Host tools, once: Ubuntu 20.04 GCC9 image + phoneME bootstrap (armhf GCC9,
# i386 host libs, Zulu JDK7) + libisl22 for the extracted cross GCC.
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    docker build --network host -t "$IMAGE" - <<'DOCKER'
FROM ubuntu:20.04
ENV DEBIAN_FRONTEND=noninteractive
RUN useradd -m -u 1000 builder
RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc-9 g++-9 make python3 perl gawk zip unzip curl ca-certificates \
    dpkg-dev file bzip2 && rm -rf /var/lib/apt/lists/*
DOCKER
fi
if [ ! -x "$SRC/tools/jdk7/bin/javac" ] || [ ! -x "$SRC/tools/sysroot/usr/bin/arm-linux-gnueabihf-gcc-9" ]; then
    docker run --rm --network host -v "$SRC":/work -w /work "$IMAGE" \
        bash -lc 'apt-get update -qq && ./scripts/bootstrap-tools.sh'
fi
if [ ! -e "$SRC/tools/sysroot/usr/lib/x86_64-linux-gnu/libisl.so.22" ]; then
    docker run --rm --network host -v "$SRC":/work -w /work "$IMAGE" bash -lc '
        set -e
        apt-get update -qq
        apt-get download libisl22 >/dev/null
        dpkg-deb -x libisl22*.deb /tmp/isl
        cp -a /tmp/isl/usr/lib/x86_64-linux-gnu/libisl.so.22* \
              /work/tools/sysroot/usr/lib/x86_64-linux-gnu/
    '
fi
sudo -n chown -R "$(id -u):$(id -g)" "$SRC/tools"
[ -d "$SRC/build" ] && sudo -n chown -R "$(id -u):$(id -g)" "$SRC/build" || true

cd "$SRC"
if ! git apply --check --reverse "$PATCH" >/dev/null 2>&1; then
    git apply "$PATCH"
fi
export LD_LIBRARY_PATH="$SRC/tools/sysroot/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# ---- ARM32 static FreeType (phoneME MIDP text) -----------------------------
if [ ! -f build/freetype-install/lib/libfreetype.a ]; then
    if [ ! -f third_party/freetype-2.14.3/CMakeLists.txt ]; then
        curl -sSL --retry 3 -o /tmp/freetype-2.14.3.tar.gz \
            https://codeload.github.com/freetype/freetype/tar.gz/refs/tags/VER-2-14-3
        rm -rf third_party/freetype-2.14.3
        mkdir -p third_party/freetype-2.14.3
        tar xzf /tmp/freetype-2.14.3.tar.gz -C third_party/freetype-2.14.3 --strip-components=1
    fi
    rm -rf build/freetype-arm build/freetype-install
    cmake -S third_party/freetype-2.14.3 -B build/freetype-arm \
        -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=arm \
        -DCMAKE_C_COMPILER="$SRC/tools/arm32/bin/gcc" \
        -DCMAKE_AR="$SRC/tools/arm32/bin/ar" \
        -DCMAKE_RANLIB="$SRC/tools/arm32/bin/ranlib" \
        -DCMAKE_EXE_LINKER_FLAGS="-static" \
        -DBUILD_SHARED_LIBS=OFF -DFT_DISABLE_ZLIB=TRUE -DFT_DISABLE_BZIP2=TRUE \
        -DFT_DISABLE_PNG=TRUE -DFT_DISABLE_HARFBUZZ=TRUE -DFT_DISABLE_BROTLI=TRUE \
        -DCMAKE_INSTALL_PREFIX="$SRC/build/freetype-install" -DCMAKE_C_FLAGS="-O2"
    cmake --build build/freetype-arm -j"$JOBS"
    cmake --install build/freetype-arm
fi

# ---- phoneME PCSL / CLDC JIT VM / MIDP / tests (GCC9 container) ------------
docker run --rm --network host --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$SRC":/work -w /work "$IMAGE" bash -lc '
        set -e
        export PATH=$PWD/tools/host32/bin:$PATH PHONEME_VM=jit JOBS='"$JOBS"'
        ./scripts/build-pcsl.sh
        ./scripts/build-cldc.sh
        ./scripts/build-midp.sh
        ./scripts/build-tests.sh
    '

# ---- low-glibc aarch64 frontend -------------------------------------------
rm -rf "$DEPS"; mkdir -p "$DEPS/frontlib" "$DEPS/wrappers"
FL=$DEPS/frontlib
for l in libSDL2-2.0.so.0 libSDL2_ttf-2.0.so.0 libSDL2_image-2.0.so.0 libGLESv1_CM.so; do
    cp -L "$SDKLIBC/usr/lib/aarch64-linux-gnu/$l" "$FL/"
done
cp -L "$SDKLIBC/usr/lib/aarch64-linux-gnu/libz.so.1" "$FL/" 2>/dev/null || \
    cp -L "$SDKLIBC/lib/libz.so.1" "$FL/"
cp -L "$SDKLIBC/usr/lib/gcc/aarch64-linux-gnu/8/libstdc++.a" "$FL/"
ln -sf libGLESv1_CM.so "$FL/libGLES_CM.so"
cat > "$DEPS/wrappers/cc" <<EOF
#!/bin/sh
exec "$SDKCC" --sysroot="$SDKLIBC" "\$@" -Wl,--allow-shlib-undefined
EOF
cat > "$DEPS/wrappers/cxx" <<EOF
#!/bin/sh
exec "$SDKCXX" --sysroot="$SDKLIBC" "\$@" -Wl,--allow-shlib-undefined
EOF
chmod +x "$DEPS/wrappers/cc" "$DEPS/wrappers/cxx"

export PHONEME_TARGET=brick PHONEME_CC="$DEPS/wrappers/cc" PHONEME_CXX="$DEPS/wrappers/cxx" \
    PHONEME_SYSROOT="$SDKLIBC" SDL2_INCLUDE="$SDKLIBC/usr/include/SDL2" \
    PHONEME_GRAPHICS_INCLUDE="$SDKLIBC/usr/include" PHONEME_LIB_DIR="$FL" \
    PHONEME_SDL_BUILD_DIR="$SRC/build/sdl-low" PHONEME_M3G_BUILD_DIR="$SRC/build/m3g-low"
rm -rf build/sdl-low build/m3g-low
if ! ./scripts/build-sdl.sh; then
    [ -x build/sdl-low/phoneme-launcher ] && [ -x build/sdl-low/phoneme-sdl ] || exit 1
    echo "warning: Brick EGL 3D link failed; using Flip GBM helpers" >&2
fi

# ---- Mali GBM GPU 3D helpers ----------------------------------------------
mkdir -p "$DEPS/gpulib"
cp -L "$MALI" "$DEPS/gpulib/libmali.so"
cp -L "$SDKLIBC/usr/lib/aarch64-linux-gnu/libz.so.1" "$DEPS/gpulib/" 2>/dev/null || \
    cp -L "$SDKLIBC/lib/libz.so.1" "$DEPS/gpulib/"
cp -L "$SDKLIBC/usr/lib/gcc/aarch64-linux-gnu/8/libstdc++.a" "$DEPS/gpulib/"
export PHONEME_TARGET=flip PHONEME_LIB_DIR="$DEPS/gpulib" \
    PHONEME_SDL_BUILD_DIR="$SRC/build/sdl-gpu" PHONEME_M3G_BUILD_DIR="$SRC/build/m3g-gpu"
rm -rf build/sdl-gpu build/m3g-gpu
./scripts/build-m3g.sh
./scripts/build-micro3d.sh
cp build/sdl-gpu/phoneme-m3g build/sdl-gpu/phoneme-micro3d build/sdl-low/

# ---- package --------------------------------------------------------------
export PHONEME_TARGET=brick PHONEME_VM=jit PHONEME_CC="$DEPS/wrappers/cc" PHONEME_CXX="$DEPS/wrappers/cxx" \
    PHONEME_SYSROOT="$SDKLIBC" SDL2_INCLUDE="$SDKLIBC/usr/include/SDL2" \
    PHONEME_GRAPHICS_INCLUDE="$SDKLIBC/usr/include" PHONEME_LIB_DIR="$FL" \
    PHONEME_SDL_BUILD_DIR="$SRC/build/sdl-low" PHONEME_M3G_BUILD_DIR="$SRC/build/m3g-gpu"
rm -rf dist/phoneME-brick-jit
./scripts/package.sh
# Release install: no self-test JARs or test runner.
rm -rf dist/phoneME-brick-jit/tests dist/phoneME-brick-jit/self-test.sh

LIBS=$SRC/dist/phoneME-brick-jit/lib
for l in libSDL2_ttf-2.0.so.0.14.1 libfreetype.so.6.16.1 libSDL2_image-2.0.so.0 \
         libpng16.so.16 libjpeg.so.62 libtiff.so.5 libwebp.so.6; do
    cp -L "$SDKLIBC/usr/lib/aarch64-linux-gnu/$l" "$LIBS/"
done
cp "$LIBS/libSDL2_ttf-2.0.so.0.14.1" "$LIBS/libSDL2_ttf-2.0.so.0"
cp "$LIBS/libfreetype.so.6.16.1" "$LIBS/libfreetype.so.6"

rm -rf dist/phoneME-brick-jit-3326
cp -a dist/phoneME-brick-jit dist/phoneME-brick-jit-3326
tar czf dist/phoneME-brick-jit-3326.tar.gz -C dist phoneME-brick-jit-3326
echo "Artifact: $SRC/dist/phoneME-brick-jit-3326.tar.gz"
md5sum "$SRC/dist/phoneME-brick-jit-3326.tar.gz"
