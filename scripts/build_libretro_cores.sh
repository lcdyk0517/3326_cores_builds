#!/bin/bash
set -e

SDK_DIR="/home/lcdyk/libretro/rk3326-sdk-proper"
BUILD_DIR="/tmp/libretro-cores-build"
OUTPUT_DIR="/home/lcdyk/libretro/output/cores"
JOBS=$(nproc)

source "${SDK_DIR}/environment-setup" aarch64

export CFLAGS="${CFLAGS} -O2 -fPIC"
export CXXFLAGS="${CXXFLAGS} -O2 -fPIC"
export LDFLAGS="${LDFLAGS}"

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
    echo "=========================================="
    echo "  Building: ${name}"
    echo "=========================================="

    cd "${BUILD_DIR}"

    if [ ! -d "${name}" ]; then
        git clone --depth 1 ${repo} ${name} 2>&1 | tail -3
    fi

    cd "${name}"
    git pull --ff-only 2>/dev/null || true

    eval "${make_cmd}" 2>&1 | tail -5

    if [ -f "${so_path}" ]; then
        ${STRIP} "${so_path}"
        cp "${so_path}" "${OUTPUT_DIR}/${so_name}"
        local size=$(ls -lh "${OUTPUT_DIR}/${so_name}" | awk '{print $5}')
        echo "[OK] ${so_name} (${size})"
        results="${results}\n  ✅ ${name} -> ${so_name} (${size})"
        build_ok=$((build_ok + 1))
    else
        echo "[FAIL] ${name}: ${so_path} not found"
        results="${results}\n  ❌ ${name} (build failed)"
        build_fail=$((build_fail + 1))
    fi
}

# 1. Genesis Plus GX (Sega)
build_core "Genesis-Plus-GX" \
    "https://github.com/libretro/Genesis-Plus-GX.git" \
    "make -f Makefile.libretro CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "genesis_plus_gx_libretro.so" \
    "genesis_plus_gx_libretro.so"

# 2. FBNeo (Arcade)
build_core "fbneo" \
    "https://github.com/libretro/fbneo.git" \
    "sed -i '/a53/s//a35/g' src/burner/libretro/Makefile 2>/dev/null; make -C src/burner/libretro CC=${CC} CXX=${CXX} AR=${AR} profile=performance platform=rpi3_64 -j${JOBS}" \
    "src/burner/libretro/fbneo_libretro.so" \
    "fbneo_libretro.so"

# 3. Stella (Atari 2600)
build_core "stella" \
    "https://github.com/stella-emu/stella.git" \
    "cd src/os/libretro && make CC=${CC} CXX=${CXX} AR=${AR} platform=aarch64 -j${JOBS}" \
    "src/os/libretro/stella_libretro.so" \
    "stella_libretro.so"

# 4. Handy (Atari Lynx)
build_core "libretro-handy" \
    "https://github.com/libretro/libretro-handy.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} platform=classic_armv8_a35 -j${JOBS}" \
    "handy_libretro.so" \
    "handy_libretro.so"

# 5. SMS Plus GX (Master System/Game Gear)
build_core "smsplus-gx" \
    "https://github.com/libretro/smsplus-gx.git" \
    "make -f Makefile.libretro CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "smsplus_libretro.so" \
    "smsplus_libretro.so"

# 6. Gearcoleco (ColecoVision)
build_core "Gearcoleco" \
    "https://github.com/drhelius/Gearcoleco.git" \
    "make -C platforms/libretro/ CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "platforms/libretro/gearcoleco_libretro.so" \
    "gearcoleco_libretro.so"

# 7. Gearsystem (Sega Master System/Game Gear/SG-1000)
build_core "Gearsystem" \
    "https://github.com/drhelius/Gearsystem.git" \
    "make -C platforms/libretro/ CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "platforms/libretro/gearsystem_libretro.so" \
    "gearsystem_libretro.so"

# 8. fMSX (MSX)
build_core "fmsx-libretro" \
    "https://github.com/libretro/fmsx-libretro.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "fmsx_libretro.so" \
    "fmsx_libretro.so"

# 9. FreeChaF (Fairchild Channel F)
build_core "freechaf" \
    "https://github.com/libretro/freechaf.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "freechaf_libretro.so" \
    "freechaf_libretro.so"

# 10. FreeIntv (Intellivision)
build_core "freeintv" \
    "https://github.com/libretro/freeintv.git" \
    "make CC=${CC} CXX=${CXX} AR=${AR} -j${JOBS}" \
    "freeintv_libretro.so" \
    "freeintv_libretro.so"

echo ""
echo "=========================================="
echo "  Build Summary"
echo "=========================================="
echo -e "${results}"
echo ""
echo "  Total: $((build_ok + build_fail))  OK: ${build_ok}  Failed: ${build_fail}"
echo "  Output: ${OUTPUT_DIR}/"
echo "=========================================="
