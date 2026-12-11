#!/usr/bin/env bash
# Static checks: bash -n on every script and ShellCheck (all severities).
# These prove syntax and common shell mistakes only; they prove nothing
# about storage (SRS §5), which is what the unit and integration suites do.
set -uo pipefail
R="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd -- "$R" || exit 2
mapfile -t files < <(find scripts labs tests -type f -name '*.sh' | LC_ALL=C sort)
fail=0
for f in "${files[@]}"; do bash -n -- "$f" || { echo "bash -n FAIL: $f"; fail=1; }; done
echo "bash -n: ${#files[@]} files checked"
if shellcheck -x -P SCRIPTDIR -S style -- "${files[@]}"; then echo "shellcheck $(shellcheck --version | sed -n 2p): 0 findings"; else fail=1; fi
exit "$fail"
