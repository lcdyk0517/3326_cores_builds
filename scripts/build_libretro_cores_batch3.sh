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

build_ok=0; build_fail=0; results=""

build_core() {
    local name="$1" repo="$2" make_cmd="$3" so_path="$4" so_name="$5"
    echo ""; echo "=== ${name} ==="
    cd "${BUILD_DIR}"
    [ ! -d "${name}" ] && git clone --depth 1 ${repo} ${name} 2>&1 | tail -2
    cd "${name}"
    eval "${make_cmd}" 2>&1 | tail -2
    if [ -f "${so_path}" ]; then
        ${STRIP} "${so_path}"
        cp "${so_path}" "${OUTPUT_DIR}/${so_name}"
        local size=$(ls -lh "${OUTPUT_DIR}/${so_name}" | awk '{print $5}')
        echo "[OK] ${so_name} (${size})"
        results="${results}  ✅ ${so_name} (${size})\n"; build_ok=$((build_ok+1))
    else
        echo "[FAIL] ${name}"; results="${results}  ❌ ${name}\n"; build_fail=$((build_fail+1))
    fi
}

# 1. melonds (NDS)
build_core "melonds" "https://github.com/libretro/melonds.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "melonds_libretro.so" "melonds_libretro.so"

# 2. mesen (NES/SNES/GB)
build_core "mesen" "https://github.com/libretro/mesen.git" \
    "make -C Libretro/ CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "Libretro/mesen_libretro.so" "mesen_libretro.so"

# 3. bsnes (SNES)
build_core "bsnes" "https://github.com/libretro/bsnes-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "bsnes_libretro.so" "bsnes_libretro.so"

# 4. swanstation (PS1)
build_core "swanstation" "https://github.com/libretro/swanstation.git" \
    "cmake -DCMAKE_TOOLCHAIN_FILE=/home/lcdyk/libretro/rk3326-sdk-proper/cmake-toolchain.cmake -DCMAKE_BUILD_TYPE=Release -DBUILD_LIBRETRO_CORE=ON . && make -j${JOBS}" \
    "swanstation_libretro.so" "swanstation_libretro.so"

# 5. ppsspp-libretro (PSP)
build_core "ppsspp" "https://github.com/hrydgard/ppsspp.git" \
    "git submodule update --init --depth 1 2>/dev/null; cmake -DCMAKE_TOOLCHAIN_FILE=/home/lcdyk/libretro/rk3326-sdk-proper/cmake-toolchain.cmake -DCMAKE_BUILD_TYPE=Release -DLIBRETRO=ON -DUSE_SYSTEM_ZLIB=ON . && make -j${JOBS}" \
    "lib/ppsspp_libretro.so" "ppsspp_libretro.so"

# 6. scummvm-libretro
build_core "scummvm" "https://github.com/libretro/scummvm.git" \
    "cd backends/platform/libretro/build && cmake -DCMAKE_TOOLCHAIN_FILE=/home/lcdyk/libretro/rk3326-sdk-proper/cmake-toolchain.cmake -DCMAKE_BUILD_TYPE=Release .. && make -j${JOBS}" \
    "backends/platform/libretro/build/scummvm_libretro.so" "scummvm_libretro.so"

# 7. opera (3DO)
build_core "opera-libretro" "https://github.com/libretro/opera-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "opera_libretro.so" "opera_libretro.so"

# 8. puae (Amiga)
build_core "puae" "https://github.com/libretro/libretro-uae.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "puae_libretro.so" "puae_libretro.so"

# 9. vice (C64)
build_core "vice-libretro" "https://github.com/libretro/vice-libretro.git" \
    "make -f Makefile.libretro CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "vice_x64_libretro.so" "vice_x64_libretro.so"

# 10. px68k (X68000)
build_core "px68k-libretro" "https://github.com/libretro/px68k-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "px68k_libretro.so" "px68k_libretro.so"

# 11. tic-80
build_core "tic-80" "https://github.com/nesbox/TIC-80.git" \
    "cmake -DCMAKE_TOOLCHAIN_FILE=/home/lcdyk/libretro/rk3326-sdk-proper/cmake-toolchain.cmake -DCMAKE_BUILD_TYPE=Release -DBUILD_LIBRETRO=ON . && make -j${JOBS}" \
    "lib/tic80_libretro.so" "tic80_libretro.so"

# 12. virtualjaguar
build_core "virtualjaguar-libretro" "https://github.com/libretro/virtualjaguar-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "virtualjaguar_libretro.so" "virtualjaguar_libretro.so"

# 13. samecdi (CDi)
build_core "same-cdi" "https://github.com/libretro/same_cdi.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} REGENIE=1 VERBOSE=1 NOWERROR=1 -j${JOBS}" \
    "samecdi_libretro.so" "samecdi_libretro.so"

# 14. theodore (Thomson MO/TO)
build_core "theodore" "https://github.com/libretro/theodore.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "theodore_libretro.so" "theodore_libretro.so"

# 15. uzem (Uzebox)
build_core "uzem-libretro" "https://github.com/libretro/uzem-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "uzem_libretro.so" "uzem_libretro.so"

# 16. x1 (Sharp X1)
build_core "x1-libretro" "https://github.com/libretro/x1-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "x1_libretro.so" "x1_libretro.so"

# 17. xroar (Dragon/Tandy CoCo)
build_core "xroar-libretro" "https://github.com/libretro/xroar-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "xroar_libretro.so" "xroar_libretro.so"

# 18. quasi88 (NEC PC-8801)
build_core "quasi88-libretro" "https://github.com/libretro/quasi88-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "quasi88_libretro.so" "quasi88_libretro.so"

# 19. bk (Elektronika BK)
build_core "bk-libretro" "https://github.com/libretro/bk-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "bk_libretro.so" "bk_libretro.so"

# 20. ep128emu (Enterprise 128)
build_core "ep128emu-libretro" "https://github.com/libretro/ep128emu-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "ep128emu_libretro.so" "ep128emu_libretro.so"

echo ""
echo "=========================================="
echo -e "${results}"
echo "  OK: ${build_ok}  Failed: ${build_fail}"
echo "=========================================="
