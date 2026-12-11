#!/usr/bin/env bash
# LAB09 verify — each fault was observed, diagnosed and reversed; fsck never ran on a mounted fs
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab09
sl_parse_common_args "$@"
sl_lab_begin verify root
sl_verify_header
f() { sl_fact_get "$1"; }
mnt="$(f mnt)"; part="$(f part)"
sl_report "-- S1 full disk"
sl_expect_true "write failed (non-zero exit)" test "$(f s1_write_rc)" -ne 0
sl_expect_true "kernel said ENOSPC" grep -q 'No space left on device' <<<"$(f s1_write_err)"
sl_expect "df Use% reached 100" 100 "$(f s1_use_full)"
sl_expect "du -x -d1 pointed at the scenario dir as the largest" "$(f s1_dir)" "$(f s1_topdir)"
sl_expect "largest file inside it is the blob" "$(f s1_blob)" "$(f s1_top)"
sl_expect_true "after removing the blob Use% < 20" test "$(f s1_use_after)" -lt 20
sl_report "-- S2 inode exhaustion"
sl_expect_true "create failed (non-zero exit)" test "$(f s2_write_rc)" -ne 0
sl_expect_true "kernel said ENOSPC" grep -q 'No space left on device' <<<"$(f s2_write_err)"
sl_expect "df -i IUse% reached 100" 100 "$(f s2_iuse_full)"
sl_expect_true "while blocks were still free (Use% < 50)" test "$(f s2_use_at_full)" -lt 50
sl_expect_true "after cleanup IUse% < 10" test "$(f s2_iuse_after)" -lt 10
sl_report "-- S3 permission denied"
sl_expect_true "reader was refused before the fix" test "$(f s3_before_rc)" -ne 0
sl_expect_true "error was EACCES" grep -q 'Permission denied' <<<"$(f s3_before_err)"
sl_expect_true "namei showed the 0700 directory as the cause" grep -Eq '^ *drwx------ +[0-9]+ +[0-9]+ +locked$' <<<"$(f s3_namei)"
sl_expect "reader succeeds after the fix" 0 "$(f s3_after_rc)"
d="$(f s3_dir)"; sl_assert_in_workdir "$d"
rc=0; sl_as_in "$d" "$(f s3_ub)" "$(f s3_gr)" "$(f s3_gr)" cat locked/report.txt >/dev/null 2>&1 || rc=$?
sl_expect "fix holds now (live re-check as the reader)" 0 "$rc"
rc=0; sl_as_in "$d" "$(f s3_ub)" "$(f s3_gr)" "$(f s3_gr)" sh -c ': >locked/new' >/dev/null 2>&1 || rc=$?
sl_expect_true "fix stays least-privilege: reader still cannot write (fs is ro now, and dir is 0750)" test "$rc" -ne 0
sl_expect "the other dir mode is exactly 0750" 750 "$(stat -c %a -- "$d/locked")"
sl_report "-- S4 wrong UUID"
sl_expect_true "findmnt --verify flagged the wrong-UUID copy" test "$(f s4_bad_verify_rc)" -ne 0
sl_expect "lab refused to mount from the wrong-UUID copy (safety exit 3)" 3 "$(f s4_bad_mount_rc)"
sl_expect "blkid gave the real UUID" "$(f fs_uuid)" "$(f s4_blkid_uuid)"
sl_expect "corrected copy verifies" 0 "$(f s4_good_verify_rc)"
src="$(sl_q findmnt -n -o SOURCE --mountpoint "$mnt")"
sl_expect "fs mounted again from the corrected copy" "$(readlink -f -- "$part")" "$(readlink -f -- "$src")"
sl_report "-- S5 fsck"
sl_expect "fsck refused while mounted (safety exit 3)" 3 "$(f s5_mounted_rc)"
sl_expect "e2fsck -n -f on the unmounted fs: exit 0" 0 "$(f s5_fsck_rc)"
sl_expect_true "e2fsck ran read-only (-n): output shows the 5 passes" grep -q 'Pass 5' <<<"$(f s5_fsck_out)"
sl_verify_finish
