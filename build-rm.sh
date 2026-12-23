#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CORE_NAME="${1:-}"

if [ -z "${CORE_NAME}" ]; then
    echo "Usage: $0 <core_name>"
    echo "  e.g: $0 quicknes"
    exit 1
fi

BUILD_SCRIPT="${SCRIPT_DIR}/scripts/build_${CORE_NAME}.sh"

if [ ! -f "${BUILD_SCRIPT}" ]; then
    echo "Error: ${BUILD_SCRIPT} not found"
    exit 1
fi

# 从构建脚本中读取实际的 CORE_NAME
ACTUAL_CORE_NAME=$(grep '^CORE_NAME=' "${BUILD_SCRIPT}" | head -1 | cut -d'"' -f2)

if [ -z "${ACTUAL_CORE_NAME}" ]; then
    ACTUAL_CORE_NAME="${CORE_NAME}"
fi

bash "${BUILD_SCRIPT}" "${SCRIPT_DIR}"

rm -rf "${SCRIPT_DIR}/${ACTUAL_CORE_NAME}"
