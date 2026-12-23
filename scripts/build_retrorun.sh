#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
require_sdk
CORE_DIR="${ROOT_DIR}/retrorun"
OUTPUT_DIR="${ROOT_DIR}/output/opt/retrorun"
PATCH_FILE="${ROOT_DIR}/patch/retrorun.patch"
RETRORUN_COMMIT="015972c744051ebecb37e4bd0496ee98a94ed726"

# Clone if needed (default branch is master, not main)
if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0="url.https://github.com/.insteadof"
    export GIT_CONFIG_VALUE_0="git@github.com:"
    git init retrorun
    cd retrorun
    git remote add origin https://github.com/navy1978/retrorun.git
    git fetch --depth 1 origin ${RETRORUN_COMMIT}
    git checkout FETCH_HEAD
    git submodule update --init --depth 1
fi

cd "${CORE_DIR}"
# Update an existing checkout to the pinned commit (no-op if already there)
git fetch --depth 1 origin "${RETRORUN_COMMIT}" 2>/dev/null || true
git checkout -f FETCH_HEAD 2>/dev/null || true
git checkout -- . 2>/dev/null || true
git clean -fd

# Apply patch
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    git apply "${PATCH_FILE}"
fi
git submodule update --init --depth 1

mkdir -p "${OUTPUT_DIR}"

# Build SDL2 versions
for arch in 64 32; do
    echo "=== Building retrorun SDL2 ${arch}-bit ==="

    if [[ "${arch}" == "64" ]]; then
        setup_sdk_environment aarch64
        LIBDIR="aarch64-linux-gnu"
    else
        setup_sdk_environment arm
        LIBDIR="arm-linux-gnueabihf"
        # environment-setup arm 硬编码了 aarch64 的 -L 路径，必须重写，
        # 否则 -lSDL2/-lpng 等会解析到 aarch64 库导致架构不匹配
        export LDFLAGS="--sysroot=${SDKTARGETSYSROOT} -L${SDKTARGETSYSROOT}/usr/lib/${LIBDIR} -L${SDKTARGETSYSROOT}/lib/${LIBDIR}"
    fi

    # 必须先 clean：陈旧的 .o 会在 -flto 链接时回放其记录的旧编译参数
    # （曾导致 "-mtls-dialect=gnu unrecognized" 的链接失败）
    make -C build/linux-sdl config=release clean 2>/dev/null || true
    rm -rf build/linux-sdl/obj

    make -C build/linux-sdl config=release -j$(nproc) \
        CXX="$CXX" \
        SDL_CONFIG=/bin/true \
        SDL_CFLAGS="-I${SDKTARGETSYSROOT}/usr/include/SDL2 -D_REENTRANT" \
        SDL_LIBS="-L${SDKTARGETSYSROOT}/usr/lib/${LIBDIR} -lSDL2" \
        PKG_CONFIG=/bin/true \
        PNG_LIBS="-lpng" \
        LDLIBS="-lstdc++fs"

    if [[ "${arch}" == "64" ]]; then
        cp retrorun-sdl2 "${OUTPUT_DIR}/retrorunsdl"
        ${STRIP} "${OUTPUT_DIR}/retrorunsdl"
    else
        cp retrorun-sdl2 "${OUTPUT_DIR}/retrorunsdl32"
        ${STRIP} "${OUTPUT_DIR}/retrorunsdl32"
    fi

    echo "=== Done: SDL2 ${arch}-bit ==="
done

# Build go2 (native DRM) versions
for arch in 64 32; do
    echo "=== Building retrorun go2 (DRM) ${arch}-bit ==="

    if [[ "${arch}" == "64" ]]; then
        setup_sdk_environment aarch64
        LIBDIR="aarch64-linux-gnu"
    else
        setup_sdk_environment arm
        LIBDIR="arm-linux-gnueabihf"
        export LDFLAGS="--sysroot=${SDKTARGETSYSROOT} -L${SDKTARGETSYSROOT}/usr/lib/${LIBDIR} -L${SDKTARGETSYSROOT}/lib/${LIBDIR}"
    fi

    make -C build/gmake config=release clean 2>/dev/null || true
    rm -rf build/gmake/obj

    export LDFLAGS="${LDFLAGS} -lstdc++fs"
    make -C build/gmake config=release -j$(nproc) CXX="$CXX"

    if [[ "${arch}" == "64" ]]; then
        cp retrorun "${OUTPUT_DIR}/retrorun"
        ${STRIP} "${OUTPUT_DIR}/retrorun"
    else
        cp retrorun "${OUTPUT_DIR}/retrorun32"
        ${STRIP} "${OUTPUT_DIR}/retrorun32"
    fi

    echo "=== Done: go2 ${arch}-bit ==="
done

echo "=== All retrorun builds complete ==="
ls -lh "${OUTPUT_DIR}/"
