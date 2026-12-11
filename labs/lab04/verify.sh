#!/usr/bin/env bash
# LAB04 verify — findmnt matches source/target/options; ro write refused; /etc/fstab untouched
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab04
sl_parse_common_args "$@"
sl_lab_begin verify root
sl_verify_header
part="$(sl_fact_get part)"; mnt="$(sl_fact_get mnt)"; tab="$(sl_fact_get fstab_copy)"
sl_assert_in_workdir "$mnt"; sl_assert_in_workdir "$tab"
fm="$(sl_q findmnt -J -o SOURCE,TARGET,FSTYPE,OPTIONS --mountpoint "$mnt")"
sl_expect "findmnt source is our partition" "$part" "$(jq -r '.filesystems[0].source' <<<"$fm")"
sl_expect "findmnt target is the lab dir" "$mnt" "$(jq -r '.filesystems[0].target' <<<"$fm")"
sl_expect "findmnt fstype" ext4 "$(jq -r '.filesystems[0].fstype' <<<"$fm")"
opts=",$(jq -r '.filesystems[0].options' <<<"$fm"),"
sl_report "   options: ${opts:1:-1}"
for o in ro nodev nosuid noexec noatime; do
  sl_expect_true "mount option '$o' active (from the lab fstab copy)" grep -q ",$o," <<<"$opts"
done
if sh -c ': >"$1"' sh "$mnt/verify-probe" 2>/dev/null; then sl_fail "write on ro mount was allowed"; rm -f -- "$mnt/verify-probe"
else sl_pass "write on the ro mount is refused (live check)"; fi
rec="$(sl_fact_get ro_write_error)"; sl_report "   recorded ro error during setup: $rec"
sl_expect_true "setup's ro experiment failed with EROFS" grep -q 'Read-only file system' <<<"$rec"
sl_expect "data written while rw survives remount/umount/mount" "$(sl_fact_get note_sha)" "$(sha256sum -- "$mnt/note.bin" | cut -d' ' -f1)"
vrc=0; vout="$(sl_q findmnt --verify --tab-file "$tab" 2>&1)" || vrc=$?
sl_report "   findmnt --verify --tab-file: rc=$vrc $(tr '\n' ' ' <<<"$vout")"
sl_expect "findmnt --verify accepts the lab fstab copy" 0 "$vrc"
sl_expect "setup-time verify of the lab fstab copy" 0 "$(sl_fact_get fstab_verify_rc)"
etc_now="absent"; [[ -f /etc/fstab ]] && etc_now="$(sha256sum -- /etc/fstab | cut -d' ' -f1)"
sl_expect "/etc/fstab unchanged (sha256)" "$(sl_fact_get etc_fstab_sha)" "$etc_now"
if [[ -f /etc/fstab ]] && grep -q "$(sl_fact_get fs_uuid)" /etc/fstab; then sl_fail "lab UUID found in /etc/fstab"
else sl_pass "lab UUID is not in /etc/fstab"; fi
sl_verify_finish
