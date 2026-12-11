#!/usr/bin/env bash
# Mock mutator: records the call, changes nothing. Used only with SL_TEST_MODE=1.
# Per-command exit code: $SL_MOCK_FIX/exec-<cmd>.rc (default 0).
set -u
cmd="$1"; shift
printf '%s\n' "$cmd $*" >>"${SL_MOCK_LOG:?}"
rc=0; [[ -f "${SL_MOCK_FIX:-/nonexistent}/exec-$cmd.rc" ]] && rc="$(cat -- "$SL_MOCK_FIX/exec-$cmd.rc")"
exit "$rc"
