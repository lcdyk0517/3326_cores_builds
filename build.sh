#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CORE_NAME="$1"

if [ -z "${CORE_NAME}" ]; then
    echo "Usage: $0 <core_name>"
    echo "  e.g: $0 QuickNES_Core"
    exit 1
fi

BUILD_SCRIPT="${SCRIPT_DIR}/scripts/build_${CORE_NAME}.sh"

if [ ! -f "${BUILD_SCRIPT}" ]; then
    echo "Error: ${BUILD_SCRIPT} not found"
    exit 1
fi

exec "${BUILD_SCRIPT}" "${SCRIPT_DIR}"
