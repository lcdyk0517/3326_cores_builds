#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
CORE_NAME="freej2mesa"
CORE_DIR="${ROOT_DIR}/${CORE_NAME}"
require_sdk
COMMIT="8be140f6d0b80946ea2106205fc2b663e58c7371"

if [ ! -d "${CORE_DIR}" ]; then
    echo "Cloning ${CORE_NAME}..."
    cd "${ROOT_DIR}"
    git clone --depth 1 https://github.com/lcdyk0517/${CORE_NAME}.git
fi

cd "${CORE_DIR}"
git fetch --depth 1 origin "${COMMIT}"
git checkout FETCH_HEAD
git reset --hard FETCH_HEAD

# Apply patch
PATCH_FILE="${ROOT_DIR}/patch/freej2mesa.patch"
if [ -f "${PATCH_FILE}" ]; then
    echo "Applying patch..."
    patch -Np1 < "${PATCH_FILE}" 2>/dev/null || true
fi

# Load SDK environment
export PATH="${SDK_DIR}/jdk11/bin:${SDK_DIR}/ant/bin:${PATH}"
export JAVA_HOME="${SDK_DIR}/jdk11"

build_variant() {
    local arch=$1
    local make_arch=$2
    local output_dir

    if [ "$arch" = "aarch64" ]; then
        output_dir="${ROOT_DIR}/output/opt/freej2mesa"
    else
        output_dir="${ROOT_DIR}/output/opt/freej2mesa-32"
    fi

    echo "=== Building ${arch} ==="
    setup_sdk_environment "${arch}"
    # Native makefiles omit LDFLAGS completely, including at their link steps.
    local native_flags="--sysroot=${SDKTARGETSYSROOT} -B${SDKTARGETSYSROOT}/usr/lib/${HOST}/ -L${SDKTARGETSYSROOT}/usr/lib/${HOST} -L${SDKTARGETSYSROOT}/lib/${HOST}"
    export CC="${CC} ${native_flags}"
    export CXX="${CXX} ${native_flags}"

    mkdir -p "${output_dir}"

    # Build native libs
    cd cpp/native
    make -f Makefile.sdlmixer.${make_arch} clean 2>/dev/null || true
    make -f Makefile.sdlmixer.${make_arch}
    cp libaudio.so "${output_dir}/libaudio.so"

    make -f Makefile.micro3d.${make_arch} clean 2>/dev/null || true
    make -f Makefile.micro3d.${make_arch}
    cp libmicro3d.so "${output_dir}/libmicro3d.so"

    make -f Makefile.m3g.${make_arch} clean 2>/dev/null || true
    make -f Makefile.m3g.${make_arch}
    cp libm3g.so "${output_dir}/libm3g.so"
    cd ../..

    # Build SDL2 frontend
    cd cpp/sdl2
    ${CXX} ${CXXFLAGS} -std=c++11 \
        sdl2_interface_general.cpp cJSON.c -o sdl_interface ${LDFLAGS} -lSDL2 -lSDL2_ttf -lpthread
    cp sdl_interface "${output_dir}/sdl_interface"
    cd ../..

    echo "=== Done ${arch} ==="
    ls -lh "${output_dir}/"
}

# 1. Build Java code
echo "=== Building Java ==="
ant
mkdir -p "${ROOT_DIR}/output/opt/freej2mesa" "${ROOT_DIR}/output/opt/freej2mesa-32"
cp build/freej2me-sdl.jar "${ROOT_DIR}/output/opt/freej2mesa/"
cp build/freej2me-sdl.jar "${ROOT_DIR}/output/opt/freej2mesa-32/"

# 2. Copy config files
cp keymap.cfg "${ROOT_DIR}/output/opt/freej2mesa/" 2>/dev/null || true
cp -r shaders/ "${ROOT_DIR}/output/opt/freej2mesa/" 2>/dev/null || true
cp keymap.cfg "${ROOT_DIR}/output/opt/freej2mesa-32/" 2>/dev/null || true
cp -r shaders/ "${ROOT_DIR}/output/opt/freej2mesa-32/" 2>/dev/null || true

# 3. Build both architectures
build_variant "aarch64" "arm64"
build_variant "arm" "arm32"
