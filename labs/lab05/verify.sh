#!/usr/bin/env bash
# LAB05 verify — access matrix for three numeric identities follows mode bits and ACLs
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab05
sl_parse_common_args "$@"
sl_lab_begin verify root acl
sl_verify_header
mnt="$(sl_fact_get mnt)"; sl_assert_in_workdir "$mnt"
ua="$(sl_fact_get ua)"; ub="$(sl_fact_get ub)"; uc="$(sl_fact_get uc)"; ga="$(sl_fact_get ga)"; gs="$(sl_fact_get gs)"
for id in "$ua" "$ub" "$uc"; do
  if getent passwd "$id" >/dev/null; then sl_fail "uid $id unexpectedly has an account"; else sl_pass "uid $id has no account (numeric-only identity)"; fi
done

# who: A=owner (groups ga,gs), B=member of gs, C=other (no groups)
can() {  # who op path -> yes/no
  local who="$1" op="$2" p="$3" u g grp
  case "$who" in A) u=$ua g=$ga grp="$gs" ;; B) u=$ub g=$ub grp="$gs" ;; C) u=$uc g=$uc grp=- ;; esac
  if sl_as_in "$mnt" "$u" "$g" "$grp" test "-$op" "$p" 2>/dev/null; then printf yes; else printf no; fi
}
row() { sl_expect "$1 $2 $3" "$4" "$(can "$1" "$2" "$3")"; }
sl_report "   access matrix (op r=read w=write x=search/exec):"
row A r private yes; row A w private yes; row B r private no;  row C r private no
row A w shared yes;  row B w shared yes;  row B x shared yes;  row C r shared no; row C w shared no
row A w public.txt yes; row B r public.txt yes; row B w public.txt no; row C r public.txt yes; row C w public.txt no

sl_expect "umask 027 -> new file mode 640" 640 "$(sl_fact_get mode_u027)"
sl_expect "umask 077 -> new file mode 600" 600 "$(sl_fact_get mode_u077)"
sl_expect "setgid dir: B's new file inherits group gs" "$gs" "$(sl_fact_get group_from_b)"
sl_expect "shared dir mode is 2770 (setgid)" 2770 "$(stat -c %a -- "$mnt/shared")"

if [[ "$(sl_fact_get acl)" == available ]]; then
  row C r acl yes; row C x acl yes; row C w acl no; row B r acl no
  row C r acl/doc.txt yes; row C w acl/doc.txt no; row B r acl/doc.txt no
  fa="$(getfacl -p --omit-header -- "$mnt/acl/doc.txt" 2>/dev/null)"
  sl_report "   getfacl acl/doc.txt: $(tr '\n' ' ' <<<"$fa")"
  sl_expect_true "ACL entry user:$uc:r-- present" grep -q "^user:$uc:r--" <<<"$fa"
  sl_expect_true "ACL mask entry present" grep -q '^mask::' <<<"$fa"
  sl_expect_true "ls shows '+' for a file with an ACL" sh -c 'ls -ld -- "$1" | cut -c11 | grep -q "+"' sh "$mnt/acl/doc.txt"
else
  sl_report "   ACL not supported by this filesystem/kernel: ACL rows NOT EXECUTED"
  sl_pass "ACL availability recorded (unavailable)"
fi
sl_verify_finish
