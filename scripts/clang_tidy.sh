#!/usr/bin/env bash
# Run clang-tidy and fail on any finding that .clang-tidy promotes to an error.
#
# Usage: scripts/clang_tidy.sh BUILD_DIR [BASE_COMMIT]
#
#   Without BASE_COMMIT every src/**/*.cpp is checked (slow, over an hour in CI).
#   With BASE_COMMIT only files changed since that commit are checked. A changed
#   header selects the .cpp next to it; other users of the header are only
#   covered by a full run. A changed .clang-tidy always triggers a full run.
#
# The complete output is written to tidy-report.txt.
set -euo pipefail

build_dir="$1"
base="${2:-}"
report="tidy-report.txt"

cd "$(dirname "${BASH_SOURCE[0]}")/.."
: > "${report}"

if [[ -n "${base}" ]]; then
  changed="$(git diff --name-only --diff-filter=d "${base}" HEAD -- src .clang-tidy)"
  if grep -qx '.clang-tidy' <<< "${changed}"; then
    echo ".clang-tidy changed: checking everything"
    base=""
  fi
fi

if [[ -z "${base}" ]]; then
  mapfile -t files < <(find src -name '*.cpp' | sort)
else
  mapfile -t files < <(
    while IFS= read -r file; do
      case "${file}" in
        *.cpp) echo "${file}" ;;
        *.hpp) if [[ -f "${file%.hpp}.cpp" ]]; then echo "${file%.hpp}.cpp"; fi ;;
      esac
    done <<< "${changed}" | sort -u
  )
fi

echo "clang-tidy: ${#files[@]} file(s) to check"
if (( ${#files[@]} == 0 )); then
  exit 0
fi

status=0
printf '%s\0' "${files[@]}" \
  | xargs -0 -n 1 -P "${TIDY_JOBS:-2}" clang-tidy --quiet -p "${build_dir}" \
  > "${report}" 2>&1 || status=$?

echo "warnings: $(grep -c 'warning: ' "${report}" || true)"
echo "errors:   $(grep -c 'error: ' "${report}" || true)"
if (( status != 0 )); then
  grep 'error: ' "${report}" | sort -u || tail -n 30 "${report}"
  echo "clang-tidy failed (exit ${status})"
  exit 1
fi
