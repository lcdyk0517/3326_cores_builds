#!/bin/bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-$HERE/FBNeo-5547052}
OUT=${OUT:-$HERE/out}
ROOT=$(cd "$HERE/../../.." && pwd)
TC=${TC:-$ROOT/scripts}
WORK=${WORK:-$HERE}
PATCH=${PATCH:-$ROOT/patch/local/hbneo-3326/hbneo.patch}
COMMIT=5547052b209b5a5291aa087b5ab4f36c3904b78e
SHA=1e1e8f440c23255f28f66db88a159c2eced52b18373de0995af01e2b5b6ff73a
A35="$TC/a35-clang --rk3326-old-sdk"
A35XX="$TC/a35-clang++ --rk3326-old-sdk"
AR=${AR:-$ROOT/rk3326-sdk-proper/gcc-aarch64-9.2/bin/aarch64-none-linux-gnu-ar}
STRIP=${STRIP:-$ROOT/rk3326-sdk-proper/gcc-aarch64-9.2/bin/aarch64-none-linux-gnu-strip}
JOBS=${JOBS:-4}
export SOURCE_DATE_EPOCH=1765500000

mkdir -p "$WORK" "$OUT"
if [ ! -f "$SRC/.hbneo-patched" ]; then
  rm -rf "$SRC"; mkdir -p "$SRC"
  TARBALL=${TARBALL:-$HERE/FBNeo-5547052.tar.gz}
  [ -f "$TARBALL" ] || curl -L --retry 3 -o "$TARBALL" "https://codeload.github.com/libretro/FBNeo/tar.gz/$COMMIT"
  echo "$SHA  $TARBALL" | sha256sum -c -
  tar xzf "$TARBALL" -C "$SRC" --strip-components=1
  patch -p1 -d "$SRC" < "$PATCH"
  touch "$SRC/.hbneo-patched"
fi

make -C "$SRC/src/burner/libretro" platform=unix generate-files
python3 "$HERE/filter_driverlist_keep.py" "$SRC/src/dep/generated/driverlist.h" "$HERE/hbneo-keep.txt"
make -C "$SRC/src/burner/libretro" clean
[ "$(grep -c '^\s*&BurnDrv' "$SRC/src/dep/generated/driverlist.h")" = "8395" ]

make -C "$SRC/src/burner/libretro" platform=unix -j"$JOBS" TARGET_NAME=hbneo \
  GIT_VERSION=5547052-hbneo GIT_DATE=261210 \
  CC="$A35" CXX="$A35XX" AR="$AR" \
  PLATFORM_DEFINES="-ffunction-sections -fdata-sections -ffile-prefix-map=$SRC=/src/hbneo -fmacro-prefix-map=$SRC=/src/hbneo" \
  LDFLAGS="-fPIC -lpthread -static-libstdc++ -static-libgcc -Wl,--gc-sections -Wl,--build-id=none"

cp "$SRC/src/burner/libretro/hbneo_libretro.so" "$OUT/hbneo_libretro.so"
"$STRIP" --strip-unneeded "$OUT/hbneo_libretro.so"
[ "$HERE/hbneo_libretro.info" = "$OUT/hbneo_libretro.info" ] || cp "$HERE/hbneo_libretro.info" "$OUT/hbneo_libretro.info"
file "$OUT/hbneo_libretro.so"
md5sum "$OUT/hbneo_libretro.so"
