#!/usr/bin/env bash
# LAB07 verify — LV and filesystem grew; checksums unchanged; shrink and over-growth refused
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab07
sl_parse_common_args "$@"
sl_lab_begin verify root lvm
sl_verify_header
f() { sl_fact_get "$1"; }
mnt="$(f mnt)"
sl_report "   before: $(f before_df)"
sl_report "   after : $(f after_df)"
sl_expect "LV grew by exactly 200 MiB" $(( $(f before_lv_b) + 200*1024*1024 )) "$(f after_lv_b)"
sl_expect "LV size now (live)" "$(f after_lv_b)" "$(sl_lv_size_b "$(f loop)" "$(f vg)" "$(f lv)")"
sl_expect_true "filesystem size grew online" test "$(f after_fs_b)" -gt "$(f before_fs_b)"
sl_expect_true "inode total grew with the filesystem" test "$(f after_inodes)" -gt "$(f before_inodes)"
sl_expect_true "filesystem stayed mounted rw during growth" grep -qw rw <<<"$(sl_q findmnt -n -o OPTIONS --mountpoint "$mnt" | tr , ' ')"
sl_expect "data checksums unchanged after growth" "$(cat -- "$(f manifest)")" "$(sl_manifest "$mnt/data")"
sl_expect "shrink request refused (safety exit 3)" 3 "$(f shrink_rc)"
sl_expect "growth beyond free extents refused (safety exit 3)" 3 "$(f overfree_rc)"
sl_verify_finish
