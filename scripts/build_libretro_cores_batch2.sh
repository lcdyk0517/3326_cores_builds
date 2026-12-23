#!/bin/bash
set -e

SDK_DIR="/home/lcdyk/libretro/rk3326-sdk-proper"
BUILD_DIR="/tmp/libretro-cores-build"
OUTPUT_DIR="/home/lcdyk/libretro/output/cores"
JOBS=$(nproc)

source "${SDK_DIR}/environment-setup" aarch64

export CFLAGS="${CFLAGS} -O2 -fPIC"
export CXXFLAGS="${CXXFLAGS} -O2 -fPIC"

mkdir -p "${BUILD_DIR}" "${OUTPUT_DIR}"

build_ok=0
build_fail=0
results=""

build_core() {
    local name="$1"
    local repo="$2"
    local make_cmd="$3"
    local so_path="$4"
    local so_name="$5"

    echo ""
    echo "=== Building: ${name} ==="
    cd "${BUILD_DIR}"

    if [ ! -d "${name}" ]; then
        git clone --depth 1 ${repo} ${name} 2>&1 | tail -3
    fi

    cd "${name}"
    eval "${make_cmd}" 2>&1 | tail -3

    if [ -f "${so_path}" ]; then
        ${STRIP} "${so_path}"
        cp "${so_path}" "${OUTPUT_DIR}/${so_name}"
        local size=$(ls -lh "${OUTPUT_DIR}/${so_name}" | awk '{print $5}')
        echo "[OK] ${so_name} (${size})"
        results="${results}  ✅ ${name} -> ${so_name} (${size})\n"
        build_ok=$((build_ok + 1))
    else
        echo "[FAIL] ${name}"
        results="${results}  ❌ ${name}\n"
        build_fail=$((build_fail + 1))
    fi
}

# 1. a5200 (Atari 5200)
build_core "a5200" \
    "https://github.com/libretro/a5200.git" \
    "sed -i 's/a53/a35/g' Makefile 2>/dev/null; make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "a5200_libretro.so" "a5200_libretro.so"

# 2. atari800
build_core "libretro-atari800" \
    "https://github.com/libretro/libretro-atari800.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} platform=arkos -j${JOBS}" \
    "atari800_libretro.so" "atari800_libretro.so"

# 3. bluemsx
build_core "blueMSX-libretro" \
    "https://github.com/libretro/blueMSX-libretro.git" \
    "make -f Makefile.libretro CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "bluemsx_libretro.so" "bluemsx_libretro.so"

# 4. cap32 (Amstrad CPC)
build_core "libretro-cap32" \
    "https://github.com/libretro/libretro-cap32.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "cap32_libretro.so" "cap32_libretro.so"

# 5. crocods (Amstrad CPC)
build_core "libretro-crocods" \
    "https://github.com/libretro/libretro-crocods.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "crocods_libretro.so" "crocods_libretro.so"

# 6. geolith (Neo Geo)
build_core "geolith-libretro" \
    "https://github.com/libretro/geolith-libretro.git" \
    "sed -i 's/a53/a35/g' libretro/Makefile 2>/dev/null; sed -i 's/rpi3_64/rk3326/g' libretro/Makefile 2>/dev/null; make -C libretro CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "libretro/geolith_libretro.so" "geolith_libretro.so"

# 7. gw (Game & Watch)
build_core "gw-libretro" \
    "https://github.com/libretro/gw-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "gw_libretro.so" "gw_libretro.so"

# 8. hatari (Atari ST)
build_core "hatari" \
    "https://github.com/libretro/hatari.git" \
    "make -f Makefile.libretro CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "hatari_libretro.so" "hatari_libretro.so"

# 9. lynx (Atari Lynx - beetle)
build_core "beetle-lynx-libretro" \
    "https://github.com/libretro/beetle-lynx-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "mednafen_lynx_libretro.so" "mednafen_lynx_libretro.so"

# 10. beetle-wswan (WonderSwan)
build_core "beetle-wswan-libretro" \
    "https://github.com/libretro/beetle-wswan-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "mednafen_wswan_libretro.so" "mednafen_wswan_libretro.so"

# 11. beetle-psx (PlayStation)
build_core "beetle-psx-libretro" \
    "https://github.com/libretro/beetle-psx-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "mednafen_psx_libretro.so" "mednafen_psx_libretro.so"

# 12. dosbox_pure
build_core "dosbox-pure" \
    "https://github.com/libretro/dosbox-pure.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "dosbox_pure_libretro.so" "dosbox_pure_libretro.so"

# 13. fbneo (already built, skip)
# 14. fake08 (PICO-8)
build_core "fake-08" \
    "https://github.com/jtothebell/fake-08.git" \
    "make -C platform/libretro CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "platform/libretro/fake08_libretro.so" "fake08_libretro.so"

# 15. fmsx (MSX) - already built, skip

# 16. freeintv - already built, skip

# 17. gearcoleco - already built, skip

# 18. gearsystem - already built, skip

# 19. genesis-plus-gx - already built, skip

# 20. handy - already built, skip

# 21. smsplus-gx - already built, skip

# 22. snes9x2002
build_core "snes9x2002" \
    "https://github.com/libretro/snes9x2002.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "snes9x2002_libretro.so" "snes9x2002_libretro.so"

# 23. tgbdual - already built, skip

# 24. vba-next - already built, skip

# 25. vbam - already built, skip

# 26. gambatte - already built, skip

# 27. quicknes - already built, skip

# 28. nestopia - already built, skip

# 29. mgba - already built, skip

# 30. chimerasnes - already built, skip

# 31. pokemini
build_core "pokemini" \
    "https://github.com/libretro/pokemini.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "pokemini_libretro.so" "pokemini_libretro.so"

# 32. prosystem (Atari 7800)
build_core "prosystem-libretro" \
    "https://github.com/libretro/prosystem-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "prosystem_libretro.so" "prosystem_libretro.so"

# 33. race (Neo Geo Pocket)
build_core "race-libretro" \
    "https://github.com/libretro/race-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "race_libretro.so" "race_libretro.so"

# 34. pce_fast (PC Engine)
build_core "beetle-pce-fast-libretro" \
    "https://github.com/libretro/beetle-pce-fast-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "mednafen_pce_fast_libretro.so" "mednafen_pce_fast_libretro.so"

# 35. pcfx (PC-FX)
build_core "beetle-pcfx-libretro" \
    "https://github.com/libretro/beetle-pcfx-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "mednafen_pcfx_libretro.so" "mednafen_pcfx_libretro.so"

# 36. supergrafx (PC Engine SuperGrafx)
build_core "beetle-supergrafx-libretro" \
    "https://github.com/libretro/beetle-supergrafx-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "mednafen_supergrafx_libretro.so" "mednafen_supergrafx_libretro.so"

# 37. vb (Virtual Boy)
build_core "beetle-vb-libretro" \
    "https://github.com/libretro/beetle-vb-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "mednafen_vb_libretro.so" "mednafen_vb_libretro.so"

# 38. ngp (Neo Geo Pocket)
build_core "beetle-ngp-libretro" \
    "https://github.com/libretro/beetle-ngp-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "mednafen_ngp_libretro.so" "mednafen_ngp_libretro.so"

# 39. snes9x2010 - already built, skip

# 40. snes9x - already built, skip

echo ""
echo "=========================================="
echo "  Build Summary"
echo "=========================================="
echo -e "${results}"
echo "  Total: $((build_ok + build_fail))  OK: ${build_ok}  Failed: ${build_fail}"
echo "  Output: ${OUTPUT_DIR}/"
echo "=========================================="
