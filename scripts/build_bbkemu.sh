#!/bin/bash
set -e

source "$(dirname -- "${BASH_SOURCE[0]}")/common.sh" "${1:-}"
setup_rust_aarch64
CORE_DIR="${ROOT_DIR}/BBKEmu"
OUTPUT_DIR="${ROOT_DIR}/output/64"

if [ ! -d "${CORE_DIR}" ]; then
    cd "${ROOT_DIR}"
    git -c url.https://github.com/.insteadof=git@github.com: clone --depth 1 https://github.com/jiangxincode/BBKEmu.git
fi

cd "${CORE_DIR}"
git pull --ff-only 2>/dev/null || true

cargo build --release --target aarch64-unknown-linux-gnu

mkdir -p "${OUTPUT_DIR}"
cp target/aarch64-unknown-linux-gnu/release/libbbkemu.so "${OUTPUT_DIR}/bbkemu_libretro.so"

echo "=== Done ==="
ls -lh "${OUTPUT_DIR}/bbkemu_libretro.so"
