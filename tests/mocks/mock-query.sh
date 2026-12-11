#!/usr/bin/env bash
# Mock read-only query: prints a fixture chosen by command + key flag.
# Fixture: $SL_MOCK_FIX/<key>.out (missing => exit 1, i.e. "not found").
# Optional exit code: $SL_MOCK_FIX/<key>.rc
set -u
cmd="$1"; shift
printf '%s\n' "$cmd $*" >>"${SL_MOCK_QLOG:?}"
key="$cmd"
case "$cmd" in
  findmnt)
    for a in "$@"; do
      case "$a" in
        --mountpoint) key=findmnt-mountpoint ;;
        --source) key=findmnt-source ;;
        --verify) key=findmnt-verify ;;
        --tab-file) [[ "$key" == findmnt ]] && key=findmnt-tab ;;
      esac
    done ;;
esac
f="${SL_MOCK_FIX:?}/$key.out"
[[ -f "$f" ]] || exit 1
cat -- "$f"
rc=0; [[ -f "$SL_MOCK_FIX/$key.rc" ]] && rc="$(cat -- "$SL_MOCK_FIX/$key.rc")"
exit "$rc"
