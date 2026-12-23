#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-20G}"
KEEP_GOING="${KEEP_GOING:-0}"
FORCE="${FORCE:-0}"
ARGS=()
for ARG in "$@"; do
    case "${ARG}" in
        -k|--keep-going) KEEP_GOING=1 ;;
        -f|--force) FORCE=1 ;;
        *) ARGS+=("${ARG}") ;;
    esac
done
set -- "${ARGS[@]}"
CORE_NAME="${1:-}"

# A recipe is up to date when the hash of its inputs matches the one saved after
# its last successful build: the recipe, shared helpers, the patches it uses and
# the SDK's environment files. Pinned commits live in the recipes, so they are
# covered. Delete output/.stamps (or pass --force) to rebuild regardless; the
# hash does not see edits inside the SDK sysroot or builds of other recipes it
# depends on (e.g. sdl2), so use --force after changing those.
STAMP_DIR="${SCRIPT_DIR}/output/.stamps"

recipe_hash() {
    local name="$1" script="${SCRIPT_DIR}/scripts/build_$1.sh"
    local lower entry base
    lower="$(printf '%s' "${name}" | tr '[:upper:]' '[:lower:]')"
    {
        cat "${script}" "${SCRIPT_DIR}/scripts/common.sh"
        for entry in "${SCRIPT_DIR}"/scripts/{sdk-cc.sh,rust-linker-aarch64.sh,cpymo-build-flags.mk}; do
            [ -f "${entry}" ] && cat "${entry}"
        done
        [ -d "${SCRIPT_DIR}/scripts/cmake" ] && find "${SCRIPT_DIR}/scripts/cmake" -type f | sort | xargs cat
        for entry in "${SCRIPT_DIR}"/patch/*; do
            [ -e "${entry}" ] || continue
            base="$(basename "${entry}")"
            if grep -qF -- "${base}" "${script}" ||
               [[ "$(printf '%s' "${base}" | tr '[:upper:]' '[:lower:]')" == "${lower}"* ]]; then
                echo "patch:${base}"
                find "${entry}" -type f | sort | xargs cat
            fi
        done
        echo "sdk:${SDK_DIR:-${SCRIPT_DIR}/rk3326-sdk-proper}"
        cat "${SDK_DIR:-${SCRIPT_DIR}/rk3326-sdk-proper}"/{environment-setup,cmake-toolchain.cmake} 2>/dev/null
    } | sha256sum | cut -d' ' -f1
}

recipe_up_to_date() {
    [ "${FORCE}" != "1" ] && [ -f "${STAMP_DIR}/$1" ] &&
        [ "$(cat "${STAMP_DIR}/$1")" = "$(recipe_hash "$1")" ]
}

recipe_stamp() {
    mkdir -p "${STAMP_DIR}"
    recipe_hash "$1" > "${STAMP_DIR}/$1"
}

# --stamp <name>...: record recipes as up to date for their current inputs, e.g.
# after building them outside build.sh.
if [ "${CORE_NAME}" = "--stamp" ]; then
    shift
    for NAME in "$@"; do
        [ -f "${SCRIPT_DIR}/scripts/build_${NAME}.sh" ] || { echo "Error: unknown recipe ${NAME}" >&2; exit 1; }
        recipe_stamp "${NAME}"
    done
    exit 0
fi

if [ -z "${CORE_NAME}" ]; then
    echo "Usage: $0 [-k|--keep-going] <core_name|all>"
    echo "  -k, --keep-going  with 'all', skip failed builds and summarize at the end"
    echo "  --stamp <name>... mark recipes as up to date without building them"
    echo "  -f, --force       with 'all', rebuild even recipes whose inputs are unchanged"
    echo "  e.g: $0 quicknes"
    exit 1
fi

if [ "${CORE_NAME}" = "all" ]; then
    shopt -s nullglob
    BUILD_SCRIPTS=("${SCRIPT_DIR}"/scripts/build_*.sh)
    if [ "${#BUILD_SCRIPTS[@]}" -eq 0 ]; then
        echo "Error: no build scripts found in ${SCRIPT_DIR}/scripts" >&2
        exit 1
    fi

    PASSED=()
    FAILED=()
    SKIPPED=()
    for BUILD_SCRIPT in "${BUILD_SCRIPTS[@]}"; do
        NAME="$(basename "${BUILD_SCRIPT}" .sh)"
        NAME="${NAME#build_}"
        if recipe_up_to_date "${NAME}"; then
            echo "=== Up to date, skipping ${NAME} ==="
            SKIPPED+=("${NAME}")
            continue
        fi
        echo "=== Building ${NAME} ==="
        if bash "${BUILD_SCRIPT}" "${SCRIPT_DIR}"; then
            recipe_stamp "${NAME}"
            PASSED+=("${NAME}")
        else
            STATUS=$?
            echo "Error: ${NAME} failed (exit ${STATUS})" >&2
            FAILED+=("${NAME} (exit ${STATUS})")
            if [ "${KEEP_GOING}" != "1" ]; then
                exit "${STATUS}"
            fi
            echo "=== Skipping ${NAME}, continuing ==="
        fi
    done

    echo
    echo "=== Build summary ==="
    echo "Built:      ${#PASSED[@]}"
    echo "Up to date: ${#SKIPPED[@]}"
    echo "Failed:     ${#FAILED[@]}"
    if [ "${USE_CCACHE:-1}" != "0" ] && command -v ccache >/dev/null; then
        echo
        echo "=== ccache ==="
        ccache --show-stats | grep -E 'Hits|Misses|Cache size'
    fi
    if [ "${#FAILED[@]}" -gt 0 ]; then
        printf '  - %s\n' "${FAILED[@]}"
        exit 1
    fi
    echo "=== All builds completed ==="
    exit 0
fi

BUILD_SCRIPT="${SCRIPT_DIR}/scripts/build_${CORE_NAME}.sh"

if [ ! -f "${BUILD_SCRIPT}" ]; then
    echo "Error: ${BUILD_SCRIPT} not found"
    exit 1
fi

bash "${BUILD_SCRIPT}" "${SCRIPT_DIR}"
recipe_stamp "${CORE_NAME}"
