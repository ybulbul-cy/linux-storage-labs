#!/usr/bin/env bash
# LAB09 setup — troubleshooting sandbox: full disk, no inodes, EACCES, wrong UUID, fsck read-only
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab09
sl_parse_common_args "$@"
sl_lab_begin setup root
# 128 MiB fs, only 1024 inodes and no root reserve, so both limits are reachable quickly.
sl_build_mounted 128 rw,nodev,nosuid,noexec -N 1024 -m 0
mnt="$SL_B_MNT"; part="$SL_B_PART"; uuid="$SL_B_UUID"
if [[ "$SL_DRY_RUN" == 1 ]]; then
  printf '[dry-run] would run 5 scenarios: ENOSPC, inode exhaustion, EACCES, wrong UUID, fsck -n on unmounted fs\n' >&2; exit 0
fi
lab_rm_file() { sl_assert_in_workdir "$1"; [[ -f "$1" && ! -L "$1" ]] || sl_die "$SL_E_SAFETY" "not a lab file: $1"; sl_mut rm -- "$1"; }
use_pct() { sl_q df --output=pcent -- "$mnt" | tail -n1 | tr -dc 0-9; }
iuse_pct() { sl_q df --output=ipcent -- "$mnt" | tail -n1 | tr -dc 0-9; }

# --- S1: the disk fills up -------------------------------------------------
s1="$mnt/s1-$(sl_token 4)"; install -d -m 0700 -- "$s1"; blob="$s1/blob-$(sl_token 4).bin"
rc=0; err="$(dd if=/dev/zero of="$blob" bs=1M count=512 status=none 2>&1)" || rc=$?
sl_fact_set s1_write_rc "$rc"; sl_fact_str s1_write_err "$err"
sl_fact_set s1_use_full "$(use_pct)"
# Diagnose top-down: biggest directory one level under the mount, then the biggest file inside it.
topdir="$(du -x -d1 -B1 -- "$mnt" 2>/dev/null | LC_ALL=C sort -n -r | awk -F'\t' -v m="$mnt" '$2!=m {print $2; exit}')"
topfile="$(find "$topdir" -xdev -type f -printf '%b\t%p\n' | LC_ALL=C sort -n -r | head -n1 | cut -f2)"
sl_fact_str s1_topdir "$topdir"; sl_fact_str s1_top "$topfile"; sl_fact_str s1_dir "$s1"; sl_fact_str s1_blob "$blob"
lab_rm_file "$blob"; sync
sl_fact_set s1_use_after "$(use_pct)"

# --- S2: free blocks but no free inodes ----------------------------------
s2="$mnt/s2-$(sl_token 4)"; install -d -m 0700 -- "$s2"
i=0; while (( i < 5000 )); do { : >"$s2/i$i"; } 2>/dev/null || break; i=$((i+1)); done
rc=0; err="$( { : >"$s2/one-more"; } 2>&1 )" || rc=$?
sl_fact_set s2_created "$i"; sl_fact_set s2_write_rc "$rc"; sl_fact_str s2_write_err "$err"
sl_fact_set s2_iuse_full "$(iuse_pct)"; sl_fact_set s2_use_at_full "$(use_pct)"
sl_assert_in_workdir "$s2"
find "$s2" -xdev -mindepth 1 -maxdepth 1 -type f -name 'i*' -delete
rmdir -- "$s2"
sl_fact_set s2_iuse_after "$(iuse_pct)"

# --- S3: permission denied -------------------------------------------------
ua="$(sl_free_id uid)"; ub="$(sl_free_id uid)"; ga="$(sl_free_id gid)"; gr="$(sl_free_id gid)"
while [[ "$ub" == "$ua" ]]; do ub="$(sl_free_id uid)"; done
while [[ "$gr" == "$ga" ]]; do gr="$(sl_free_id gid)"; done
s3="$mnt/s3-$(sl_token 4)"; install -d -m 0711 -- "$s3"
install -d -m 0700 -o "$ua" -g "$ga" -- "$s3/locked"
printf 'quarterly figures (lab sample)\n' >"$s3/locked/report.txt"
chown "$ua:$ga" -- "$s3/locked/report.txt"; chmod 0640 -- "$s3/locked/report.txt"
sl_fact_set s3_ua "$ua"; sl_fact_set s3_ub "$ub"; sl_fact_set s3_gr "$gr"; sl_fact_str s3_dir "$s3"
rc=0; err="$(sl_as_in "$s3" "$ub" "$gr" "$gr" cat locked/report.txt 2>&1)" || rc=$?
sl_fact_set s3_before_rc "$rc"; sl_fact_str s3_before_err "$err"
sl_fact_str s3_namei "$(namei -l -- "$s3/locked/report.txt")"
# Fix: give the reader group access to exactly this dir and file, nothing wider.
chgrp "$gr" -- "$s3/locked" "$s3/locked/report.txt"; chmod 0750 -- "$s3/locked"
rc=0; out="$(sl_as_in "$s3" "$ub" "$gr" "$gr" cat locked/report.txt 2>&1)" || rc=$?
sl_fact_set s3_after_rc "$rc"; sl_fact_str s3_after_out "$out"

# --- S5a: fsck must be refused while the fs is mounted ----------------------
rc=0; ( sl_fsck_readonly "$part" ) >/dev/null 2>&1 || rc=$?
sl_fact_set s5_mounted_rc "$rc"
sl_unmount_target "$mnt"
# --- S5b: read-only fsck on the unmounted fs -------------------------------
rc=0; fout="$(sl_fsck_readonly "$part" 2>&1)" || rc=$?
sl_fact_set s5_fsck_rc "$rc"; sl_fact_str s5_fsck_out "$fout"

# --- S4: wrong UUID in a lab fstab ---------------------------------------
wrong="$(sl_uuid)"; while [[ "$wrong" == "$uuid" ]]; do wrong="$(sl_uuid)"; done
bad="$(sl_render_fstab "$wrong" "$mnt")"
rc=0; vout="$(sl_q findmnt --verify --tab-file "$bad" 2>&1)" || rc=$?
sl_fact_set s4_bad_verify_rc "$rc"; sl_fact_str s4_bad_verify_out "$vout"; sl_fact_str s4_wrong_uuid "$wrong"
rc=0; ( sl_mount_from_tab "$bad" "$mnt" ) >/dev/null 2>&1 || rc=$?
sl_fact_set s4_bad_mount_rc "$rc"
sl_fact_str s4_blkid_uuid "$(sl_q blkid -p -s UUID -o value -- "$part")"
good="$(sl_render_fstab "$uuid" "$mnt")"
rc=0; vout="$(sl_q findmnt --verify --tab-file "$good" 2>&1)" || rc=$?
sl_fact_set s4_good_verify_rc "$rc"
sl_mount_from_tab "$good" "$mnt"
sl_fact_str s4_good_tab "$good"
sl_info "LAB-09 setup done: 5 scenarios recorded, fs back on $mnt from the corrected lab fstab"
