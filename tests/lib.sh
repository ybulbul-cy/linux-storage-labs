#!/usr/bin/env bash
# Tiny test harness shared by unit and integration suites.
# shellcheck disable=SC2034  # used by the suites that source this file
T_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
T_PASS=0 T_FAIL=0 T_SKIP=0
T_RESULTS="${T_RESULTS:-}"
t_record() {  # id status desc
  printf '%-5s %-14s %s\n' "$2" "$1" "$3"
  [[ -n "$T_RESULTS" ]] && printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$T_RESULTS"
  case "$2" in PASS) T_PASS=$((T_PASS+1)) ;; FAIL) T_FAIL=$((T_FAIL+1)) ;; *) T_SKIP=$((T_SKIP+1)) ;; esac
}
t_summary() { printf '\nSUMMARY: %d passed, %d failed, %d not executed\n' "$T_PASS" "$T_FAIL" "$T_SKIP"; ((T_FAIL == 0)); }
