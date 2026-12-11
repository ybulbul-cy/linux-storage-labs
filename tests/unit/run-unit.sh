#!/usr/bin/env bash
# Unit / mock suite. Never touches a real block device: every storage
# mutation goes to tests/mocks/mock-exec.sh, every storage query to
# tests/mocks/mock-query.sh, and the registry lives in a private /tmp dir.
set -uo pipefail
# shellcheck source=../lib.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/lib.sh"

# ------------------------------------------------------------- helpers
u_env() {
  export STORAGE_LAB_BASE="$T/base" SL_TEST_MODE=1
  export SL_EXEC="$T_ROOT/tests/mocks/mock-exec.sh" SL_QUERY="$T_ROOT/tests/mocks/mock-query.sh"
  export SL_MOCK_LOG="$T/mut.log" SL_MOCK_QLOG="$T/q.log" SL_MOCK_FIX="$T/fix"
  mkdir -m 700 -- "$STORAGE_LAB_BASE" "$SL_MOCK_FIX"; : >"$SL_MOCK_LOG"; : >"$SL_MOCK_QLOG"
  # shellcheck source=../../scripts/common.sh
  source "$T_ROOT/scripts/common.sh"
  # shellcheck source=../../scripts/labkit.sh
  source "$T_ROOT/scripts/labkit.sh"
}
expect_rc() {  # expected desc cmd...
  local exp="$1" desc="$2" rc=0; shift 2
  ( "$@" ) >>"$T/case.log" 2>&1 || rc=$?
  if [[ "$rc" != "$exp" ]]; then printf 'expected rc %s, got %s: %s\n' "$exp" "$rc" "$desc"; return 1; fi
}
expect_eq() { [[ "$2" == "$3" ]] || { printf 'expected [%s] got [%s]: %s\n' "$2" "$3" "$1"; return 1; }; }
refute() { if "$@"; then printf 'unexpectedly true: %s\n' "$*"; return 1; fi; }
no_mutation() { [[ ! -s "$SL_MOCK_LOG" ]] || { printf 'mutator was called:\n'; cat -- "$SL_MOCK_LOG"; return 1; }; }
fx() { printf '%s\n' "$2" >"$SL_MOCK_FIX/$1.out"; }
fxrc() { printf '%s\n' "$2" >"$SL_MOCK_FIX/$1.rc"; }
reg_put() { local f; f="$(sl_reg_file)"; jq "$1" -- "$f" >"$T/reg.tmp"; cat -- "$T/reg.tmp" >"$f"; }
mk_run() { sl_set_workdir ""; sl_reg_init "${1:-lab03}" >/dev/null 2>&1; }
VG=gq2zk7mwpxa LV=vr4tn5ksb LVM_UUID=Ab12Cd-Ef34-Gh56-Ij78-Kl90-Mn12-Op34Qr
mk_chain() {  # registered image -> /dev/loop7 -> /dev/loop7p1, fixtures agree
  CH_IMG="$SL_WORKDIR/img-abcdef.img"; : >"$CH_IMG"; truncate -s 1M -- "$CH_IMG"
  local st; st="$(stat -c '%i %Hd:%Ld' -- "$CH_IMG")"; CH_INO="${st% *}"; CH_DEV="${st#* }"
  sl_reg_add "$(jq -nc --arg p "$CH_IMG" --argjson i "$CH_INO" --arg d "$CH_DEV" '{kind:"image",path:$p,inode:$i,dev:$d,size_mib:1}')" >/dev/null
  sl_reg_add "$(jq -nc --arg b "$CH_IMG" --argjson i "$CH_INO" --arg m "$CH_DEV" '{kind:"loop",device:"/dev/loop7",backing:$b,backing_inode:$i,backing_dev:$m}')" >/dev/null
  sl_reg_add '{"kind":"partition","device":"/dev/loop7p1","parent":"/dev/loop7","number":1}' >/dev/null
  fx_losetup "$CH_IMG" "$CH_INO" "$CH_DEV"
  fx lsblk '{"blockdevices":[{"name":"loop7","path":"/dev/loop7","type":"loop","pkname":null,"children":[{"name":"loop7p1","path":"/dev/loop7p1","type":"part","pkname":"loop7"}]}]}'
}
fx_losetup() { fx losetup "$(jq -nc --arg b "$1" --argjson i "$2" --arg m "$3" '{loopdevices:[{name:"/dev/loop7","back-file":$b,"back-ino":$i,"back-maj:min":$m}]}')"; }
mk_lvm() {  # loop7 as PV, VG, LV registered; fixtures agree
  CH_IMG="$SL_WORKDIR/img-abcdef.img"; : >"$CH_IMG"; truncate -s 1M -- "$CH_IMG"
  local st; st="$(stat -c '%i %Hd:%Ld' -- "$CH_IMG")"; CH_INO="${st% *}"; CH_DEV="${st#* }"
  sl_reg_add "$(jq -nc --arg p "$CH_IMG" --argjson i "$CH_INO" --arg d "$CH_DEV" '{kind:"image",path:$p,inode:$i,dev:$d,size_mib:1}')" >/dev/null
  sl_reg_add "$(jq -nc --arg b "$CH_IMG" --argjson i "$CH_INO" --arg m "$CH_DEV" '{kind:"loop",device:"/dev/loop7",backing:$b,backing_inode:$i,backing_dev:$m}')" >/dev/null
  sl_reg_add '{"kind":"pv","device":"/dev/loop7"}' >/dev/null
  sl_reg_add "$(jq -nc --arg n "$VG" --arg u "$LVM_UUID" '{kind:"vg",name:$n,uuid:$u,pvs:["/dev/loop7"]}')" >/dev/null
  sl_reg_add "$(jq -nc --arg v "$VG" --arg n "$LV" --arg u "$LVM_UUID" '{kind:"lv",vg:$v,name:$n,uuid:$u,path:("/dev/"+$v+"/"+$n)}')" >/dev/null
  fx_losetup "$CH_IMG" "$CH_INO" "$CH_DEV"
  fx vgs "$(jq -nc --arg n "$VG" --arg u "$LVM_UUID" '{report:[{vg:[{vg_name:$n,vg_uuid:$u,pv_count:"1",vg_free:"104857600"}]}]}')"
  fx pvs "$(jq -nc --arg u "$LVM_UUID" '{report:[{pv:[{pv_name:"/dev/loop7",vg_uuid:$u}]}]}')"
  fx lvs "$(jq -nc --arg v "$VG" --arg n "$LV" --arg u "$LVM_UUID" '{report:[{lv:[{lv_name:$n,vg_name:$v,lv_uuid:$u}]}]}')"
}

# --------------------------------------------------------------- cases
# Registry integrity (FR-05, NFR-07)
u_reg_perms_on_create() { mk_run; expect_eq "workdir/state/registry modes" "700 700 600" \
  "$(stat -c %a -- "$SL_WORKDIR") $(stat -c %a -- "$(sl_state_dir)") $(stat -c %a -- "$(sl_reg_file)")"; }
u_reg_path_outside()  { mk_run; reg_put '.resources += [{"kind":"file","path":"/etc/passwd","seq":1}]'; expect_rc 3 "outside path" sl_reg_read; }
u_reg_dotdot()        { mk_run; reg_put ".resources += [{\"kind\":\"dir\",\"path\":\"$SL_WORKDIR/a/../../x\",\"seq\":1}]"; expect_rc 3 "dot-dot" sl_reg_read; }
u_reg_mode_644()      { mk_run; chmod 644 -- "$(sl_reg_file)"; expect_rc 3 "mode 644" sl_reg_read; }
u_reg_symlink()       { mk_run; local f; f="$(sl_reg_file)"; mv -- "$f" "$f.real"; ln -s -- "$f.real" "$f"; expect_rc 3 "symlink" sl_reg_read; }
u_reg_hardlink()      { mk_run; ln -- "$(sl_reg_file)" "$SL_WORKDIR/extra-link"; expect_rc 3 "2 links" sl_reg_read; }
u_reg_extra_key()     { mk_run; reg_put '. + {"hook":"/tmp/x.sh"}'; expect_rc 3 "unknown key" sl_reg_read; }
u_reg_dup_seq()       { mk_run; reg_put ".resources += [{\"kind\":\"dir\",\"path\":\"$SL_WORKDIR/a\",\"seq\":1},{\"kind\":\"dir\",\"path\":\"$SL_WORKDIR/b\",\"seq\":1}]"; expect_rc 3 "dup seq" sl_reg_read; }
u_reg_wrong_runid()   { mk_run; reg_put '.run_id="aaaaaaaaaaaaaaaa"'; expect_rc 3 "run id" sl_reg_read; }
u_reg_wrong_uid()     { mk_run; reg_put '.uid=4242'; expect_rc 3 "uid" sl_reg_read; }
u_reg_shell_text()    { mk_run; printf 'touch %s/pwned\n' "$T" >"$(sl_reg_file)"; expect_rc 3 "shell text" sl_reg_read; [[ ! -e "$T/pwned" ]]; }
u_reg_raw_disk_loop() { mk_run; reg_put ".resources += [{\"kind\":\"loop\",\"device\":\"/dev/sda\",\"backing\":\"$SL_WORKDIR/i\",\"backing_inode\":1,\"backing_dev\":\"8:1\",\"seq\":1}]"; expect_rc 3 "raw disk as loop" sl_reg_read; }
u_reg_invalid_write_refused() { mk_run; expect_rc 3 "invalid add" sl_reg_add '{"kind":"partition","device":"/dev/nvme0n1p1","parent":"/dev/nvme0n1","number":1}'; }
u_state_dir_open()    { mk_run; chmod 755 -- "$(sl_state_dir)"; expect_rc 3 "state 755" sl_reg_read; }

# Paths, workdir and arguments (TC-02, NFR-01)
u_workdir_symlink() { local real="$STORAGE_LAB_BASE/realdiraaaaaaaa"; mkdir -m 700 -- "$real"; ln -s -- "$real" "$STORAGE_LAB_BASE/linkdiraaaaaaaa"
  expect_rc 3 "symlink workdir" sl_set_workdir "$STORAGE_LAB_BASE/linkdiraaaaaaaa"; }
u_workdir_outside_base() { expect_rc 3 "outside base" sl_set_workdir /var/lib/aaaaaaaaaaaaaaaa; }
u_workdir_noncanon()  { expect_rc 3 "non canonical" sl_set_workdir "$STORAGE_LAB_BASE/x/../aaaaaaaaaaaaaaaa"; }
u_workdir_bad_runid() { expect_rc 2 "predictable name" sl_set_workdir "$STORAGE_LAB_BASE/test"; }
u_base_outside_tmp()  { STORAGE_LAB_BASE=/home/labs expect_rc 3 "base outside /tmp,/var/tmp" sl_base; }
u_base_open_mode()    { chmod 755 -- "$STORAGE_LAB_BASE"; expect_rc 3 "base 755" sl_set_workdir ""; }
u_arg_workdir_dev()   { expect_rc 3 "--workdir /dev/sda" sl_parse_common_args --workdir /dev/sda; }
u_arg_device()        { expect_rc 3 "--device" sl_parse_common_args --device /dev/nvme0n1
                        expect_rc 3 "positional /dev/sdb" sl_parse_common_args /dev/sdb
                        expect_rc 3 "--disk=" sl_parse_common_args --disk=/dev/vda; no_mutation; }
u_arg_unknown()       { expect_rc 2 "unknown arg" sl_parse_common_args --format-everything; }
u_env_confirm_ignored() { SL_CONFIRMED=1 expect_rc 3 "env cannot confirm" bash -c "source '$T_ROOT/scripts/common.sh'; sl_require_confirm"; }
u_target_root()       { mk_run; expect_rc 3 "target /" sl_assert_in_workdir /; expect_rc 3 "dotdot" sl_assert_in_workdir "$SL_WORKDIR/../x"
                        expect_rc 3 "outside" sl_assert_in_workdir /mnt/data; }
u_symlink_component() { mk_run; ln -s /etc "$SL_WORKDIR/lnk"; expect_rc 3 "symlink component" sl_assert_in_workdir "$SL_WORKDIR/lnk/fstab"; }
u_mount_target_root() { mk_run; mk_chain; expect_rc 3 "mount on /" sl_mount /dev/loop7p1 / rw; no_mutation; }

# Executors and hooks
u_mut_not_allowlisted() { expect_rc 3 "wipefs" sl_mut wipefs -a /dev/sda; expect_rc 3 "dd" sl_mut dd if=/dev/zero of=/dev/sda; expect_rc 3 "mkfs.xfs" sl_mut mkfs.xfs /dev/sda; no_mutation; }
u_umount_force_lazy()  { expect_rc 3 "umount -l" sl_mut umount -l /x; expect_rc 3 "umount -f" sl_mut umount -f /x; expect_rc 3 "--lazy" sl_mut umount --lazy /x; no_mutation; }
u_fsck_write_modes()   { expect_rc 3 "e2fsck -p" sl_q e2fsck -p /dev/loop7p1; expect_rc 3 "e2fsck -fy" sl_q e2fsck -fy /dev/loop7p1
                         refute grep -q e2fsck -- "$SL_MOCK_QLOG"; }
u_query_not_allowlisted() { expect_rc 3 "dd as query" sl_q dd if=/dev/sda; }
u_query_write_flags()  { expect_rc 3 "losetup -d as query" sl_q losetup --list -d /dev/loop7
                         expect_rc 3 "losetup -D as query" sl_q losetup --list -D
                         expect_rc 3 "losetup attach as query" sl_q losetup --list --find "$T/x.img"
                         expect_rc 3 "sgdisk --clear as query" sl_q sgdisk -p --clear -- "$T/x.img"
                         expect_rc 3 "sgdisk -Z as query" sl_q sgdisk -Z -- "$T/x.img"
                         expect_rc 3 "e2fsck -n -y" sl_q e2fsck -n -y -- /dev/loop7p1
                         expect_rc 3 "e2fsck -n -E" sl_q e2fsck -n -E discard -- /dev/loop7p1
                         refute grep -qE '^(losetup|sgdisk|e2fsck) ' -- "$SL_MOCK_QLOG"; }
u_query_readonly_ok()  { fx losetup '{"loopdevices":[]}'; expect_rc 0 "losetup --json --list" sl_q losetup --json --list -O NAME,BACK-FILE
                         fx e2fsck 'clean'; expect_rc 0 "e2fsck -n -f" sl_q e2fsck -n -f -- /dev/loop7p1; }
u_hook_outside_mocks() { unset SL_QUERY; printf '#!/bin/sh\nexit 0\n' >"$T/evil.sh"; chmod +x "$T/evil.sh"; SL_EXEC="$T/evil.sh" expect_rc 3 "hook outside" sl_mut truncate -s 1M "$T/x"; [[ ! -e "$T/x" ]]; }
u_hook_without_testmode() { SL_TEST_MODE=0 expect_rc 3 "hook w/o test mode" sl_mut truncate -s 1M "$T/x"; [[ ! -e "$T/x" ]]; }
u_dryrun_never_executes() { SL_DRY_RUN=1 sl_mut truncate -s 1M -- "$T/x" 2>/dev/null; [[ ! -e "$T/x" ]]; no_mutation; }

# Ownership chain (TC-03)
u_chain_positive()   { mk_run; mk_chain; expect_rc 0 "mkfs on owned partition" sl_mkfs_ext4 /dev/loop7p1 fabcdef; grep -q '^mkfs.ext4 ' -- "$SL_MOCK_LOG"; }
u_loop_inode_mismatch() { mk_run; mk_chain; fx_losetup "$CH_IMG" $((CH_INO + 1)) "$CH_DEV"; expect_rc 3 "inode mismatch" sl_mkfs_ext4 /dev/loop7p1 fabcdef; no_mutation; }
u_loop_path_mismatch()  { mk_run; mk_chain; fx_losetup /var/lib/other.img "$CH_INO" "$CH_DEV"; expect_rc 3 "backing path" sl_mkfs_ext4 /dev/loop7p1 fabcdef; no_mutation; }
u_loop_query_fails()    { mk_run; mk_chain; rm -- "$SL_MOCK_FIX/losetup.out"; expect_rc 3 "fail closed" sl_mkfs_ext4 /dev/loop7p1 fabcdef; no_mutation; }
u_image_replaced()      { mk_run; mk_chain; : >"$CH_IMG.new"; mv -f -- "$CH_IMG.new" "$CH_IMG"; expect_rc 3 "image inode changed" sl_check_image "$(sl_image_res "$CH_IMG")"; }
u_partition_not_child() { mk_run; mk_chain; fx lsblk '{"blockdevices":[{"name":"loop7","path":"/dev/loop7","type":"loop","children":[]}]}'; expect_rc 3 "not a child" sl_mkfs_ext4 /dev/loop7p1 fabcdef; no_mutation; }
u_unregistered_part()   { mk_run; mk_chain; expect_rc 3 "loop7p2 unregistered" sl_mkfs_ext4 /dev/loop7p2 fabcdef; expect_rc 3 "sda1" sl_mkfs_ext4 /dev/sda1 fabcdef; no_mutation; }
u_mounted_outside()     { mk_run; mk_chain; fx findmnt-source '{"filesystems":[{"source":"/dev/loop7p1","target":"/srv/data"}]}'; expect_rc 3 "mounted outside" sl_mkfs_ext4 /dev/loop7p1 fabcdef; no_mutation; }
u_partition_attached_image() { mk_run; mk_chain; expect_rc 3 "GPT on attached image" sl_image_partition_gpt "$CH_IMG" pabcde; no_mutation; }

# fsck (TC-11)
u_fsck_mounted_refused() { mk_run; mk_chain; fx findmnt-source "{\"filesystems\":[{\"source\":\"/dev/loop7p1\",\"target\":\"$SL_WORKDIR/m-abcde\"}]}"
  expect_rc 3 "fsck while mounted" sl_fsck_readonly /dev/loop7p1; refute grep -q '^e2fsck' -- "$SL_MOCK_QLOG"; no_mutation; }
u_fsck_unmounted_readonly() { mk_run; mk_chain; fx e2fsck 'clean'; expect_rc 0 "fsck -n on unmounted" sl_fsck_readonly /dev/loop7p1; grep -q '^e2fsck -n -f -- /dev/loop7p1$' -- "$SL_MOCK_QLOG"; }

# LVM ownership (TC-09) and growth limits
u_vg_positive()        { mk_run lab06; mk_lvm; expect_rc 0 "owned VG" sl_check_vg "$(sl_find_vg_res "$VG")"; }
u_vg_foreign_pv_count(){ mk_run lab06; mk_lvm; fx vgs "$(jq -nc --arg n "$VG" --arg u "$LVM_UUID" '{report:[{vg:[{vg_name:$n,vg_uuid:$u,pv_count:"2",vg_free:"0"}]}]}')"
  expect_rc 3 "VG has 2 PVs" sl_lv_create "$VG" vzzzzzzzz 100M; expect_rc 3 "extend" sl_lv_extend "/dev/$VG/$LV" +10M; no_mutation; }
u_vg_foreign_pv_hostscan() { mk_run lab06; mk_lvm; fx pvs "$(jq -nc --arg u "$LVM_UUID" '{report:[{pv:[{pv_name:"/dev/loop7",vg_uuid:$u},{pv_name:"/dev/sdb",vg_uuid:$u}]}]}')"
  expect_rc 3 "foreign PV seen host-wide" sl_lv_create "$VG" vzzzzzzzz 100M; no_mutation; }
u_vg_unregistered_pv() { mk_run lab06; expect_rc 3 "pvcreate on unregistered loop" sl_pv_create /dev/loop9; expect_rc 3 "vgcreate unregistered pv" sl_vg_create gabcdefgh /dev/loop9; no_mutation; }
u_lv_shrink_refused()  { mk_run lab07; mk_lvm; expect_rc 3 "-100M" sl_lv_extend "/dev/$VG/$LV" -100M; expect_rc 3 "absolute 100M" sl_lv_extend "/dev/$VG/$LV" 100M; no_mutation; }
u_lv_overfree_refused(){ mk_run lab07; mk_lvm; expect_rc 3 "+200M > 100MiB free" sl_lv_extend "/dev/$VG/$LV" +200M; no_mutation
  expect_rc 0 "+50M fits" sl_lv_extend "/dev/$VG/$LV" +50M; grep -q '^lvextend ' -- "$SL_MOCK_LOG"; }

# Cleanup (FR-16, TC-12)
u_cleanup_busy_mount() { mk_run lab04; local m="$SL_WORKDIR/m-abcde"; mkdir -m 700 -- "$m"
  sl_reg_add "{\"kind\":\"dir\",\"path\":\"$m\"}" >/dev/null; sl_reg_add "{\"kind\":\"mount\",\"source\":\"/dev/loop7p1\",\"target\":\"$m\"}" >/dev/null
  fx findmnt-mountpoint "{\"filesystems\":[{\"source\":\"/dev/loop7p1\",\"target\":\"$m\",\"fstype\":\"ext4\",\"options\":\"rw\"}]}"
  fxrc exec-umount 32
  expect_rc 6 "busy umount" sl_cleanup_all
  grep -qx "umount -- $m" -- "$SL_MOCK_LOG"; refute grep -Eq -- ' (-l|-f|--lazy|--force)( |$)' "$SL_MOCK_LOG"
  [[ "$(sl_reg_list mount | wc -l)" == 1 ]]; [[ -d "$m" && -f "$(sl_reg_file)" ]]; }
u_cleanup_unregistered_workdir() { sl_set_workdir ""; mkdir -m 700 -- "$SL_WORKDIR"; : >"$SL_WORKDIR/keep"
  expect_rc 3 "no registry" sl_cleanup_all; [[ -f "$SL_WORKDIR/keep" ]]; no_mutation; }
u_cleanup_nothing() { sl_set_workdir ""; expect_rc 0 "nothing to clean" sl_cleanup_all; no_mutation; }
u_cleanup_validates_first() { mk_run lab03; mk_chain; local m="$SL_WORKDIR/m-abcde"; mkdir -m 700 -- "$m"; sl_reg_add "{\"kind\":\"dir\",\"path\":\"$m\"}" >/dev/null
  fx_losetup /var/lib/other.img "$CH_INO" "$CH_DEV"
  expect_rc 3 "tampered loop blocks all cleanup" sl_cleanup_all; no_mutation; [[ -d "$m" ]]; }

# Resource budget (NFR-03) and fstab copy
u_image_budget()   { mk_run; sl_reg_add "{\"kind\":\"image\",\"path\":\"$SL_WORKDIR/img-aaaaaa.img\",\"inode\":1,\"dev\":\"0:1\",\"size_mib\":1800}" >/dev/null
  expect_rc 3 "over 2 GiB" sl_image_create 512; no_mutation; }
u_fstab_system_refused() { mk_run; expect_rc 3 "/etc/fstab" sl_mount_from_tab /etc/fstab "$SL_WORKDIR/m-abcde"; no_mutation; }
u_fstab_two_entries() { mk_run lab04; local m="$SL_WORKDIR/m-abcde" t="$SL_WORKDIR/fstab-abcd.lab"; mkdir -m 700 -- "$m"; : >"$t"
  fx findmnt-tab "{\"filesystems\":[{\"source\":\"UUID=11111111-1111-4111-8111-111111111111\",\"target\":\"$m\"},{\"source\":\"/dev/sda1\",\"target\":\"/\"}]}"
  expect_rc 3 "two entries" sl_mount_from_tab "$t" "$m"; no_mutation; }
u_fstab_unregistered_uuid() { mk_run lab04; local m="$SL_WORKDIR/m-abcde" t="$SL_WORKDIR/fstab-abcd.lab"; mkdir -m 700 -- "$m"; : >"$t"
  fx findmnt-tab "{\"filesystems\":[{\"source\":\"UUID=11111111-1111-4111-8111-111111111111\",\"target\":\"$m\"}]}"
  expect_rc 3 "uuid not ours" sl_mount_from_tab "$t" "$m"; no_mutation; }

# Names are random, not guessable
u_names_random() { local a b seen=""; for _ in $(seq 1 40); do a="$(sl_token 10)"; [[ "$a" =~ ^[a-z2-7]{16}$ ]] || return 1
    [[ " $seen " != *" $a "* ]] || return 1; seen+=" $a"; done
  b="$(sl_free_id uid)"; refute getent passwd "$b" >/dev/null; (( b >= 300000 && b < 900000 )); }

# Script-level refusals (process boundary, real scripts, mocks only)
u_script_raw_device() { local s; for s in "$T_ROOT"/labs/lab0{2,3,6}/setup.sh; do
    expect_rc 3 "$s --device" "$s" --confirm-disposable-vm --device /dev/sda
    expect_rc 3 "$s --workdir /dev" "$s" --confirm-disposable-vm --workdir /dev/vda; done
  no_mutation; [[ -z "$(ls -A -- "$STORAGE_LAB_BASE")" ]]; }
u_script_needs_confirm() { expect_rc 3 "no confirm" "$T_ROOT/labs/lab03/setup.sh"; [[ -z "$(ls -A -- "$STORAGE_LAB_BASE")" ]]; no_mutation; }
u_verify_wrong_lab() { mk_run lab03; expect_rc 2 "lab04 verify on lab03 run" "$T_ROOT/labs/lab04/verify.sh" --workdir "$SL_WORKDIR"; }
u_dryrun_all_labs() { local n before; before="$(losetup -a 2>/dev/null | wc -l)"
  for n in 1 2 3 4 5 6 7 8 9; do expect_rc 0 "lab0$n dry-run" "$T_ROOT/labs/lab0$n/setup.sh" --dry-run || return 1; done
  no_mutation; [[ -z "$(ls -A -- "$STORAGE_LAB_BASE")" ]]; [[ "$(losetup -a 2>/dev/null | wc -l)" == "$before" ]]; }
u_preflight_missing_tool() { local b="$T/bin" d f; mkdir -p -- "$b"
  for d in /usr/local/sbin /usr/local/bin /usr/sbin /usr/bin /sbin /bin; do
    for f in "$d"/*; do [[ -x "$f" && ! -e "$b/${f##*/}" ]] && ln -s -- "$f" "$b/${f##*/}"; done; done
  rm -- "$b/sgdisk"
  PATH="$b" expect_rc 2 "preflight without sgdisk" "$T_ROOT/scripts/preflight.sh" --confirm-disposable-vm --allow-container-in-vm
  grep -q sgdisk -- "$T/case.log"
  PATH="$b" expect_rc 2 "lab02 setup without sgdisk" "$T_ROOT/labs/lab02/setup.sh" --confirm-disposable-vm
  [[ -z "$(ls -A -- "$STORAGE_LAB_BASE")" ]]; no_mutation; }

# Static safety properties of the code base (NFR-01)
u_static_no_eval_no_rmrf() { ! grep -RnE '(^|[^a-z_])eval([^a-z_]|$)|rm -rf|rm -fr|wipefs|mount -a( |$)|/dev/sd[a-z]|/dev/nvme' \
    --include='*.sh' -- "$T_ROOT/scripts" "$T_ROOT/labs" | grep -vE '^\S+:[0-9]+:\s*#|never accepted|raw block' ; }
u_static_state_never_sourced() { ! grep -RnE '(source|\.)[[:space:]]+"?\$\(?(sl_reg_file|sl_facts_file)|source .*registry|source .*facts' --include='*.sh' -- "$T_ROOT/scripts" "$T_ROOT/labs"; }

# --------------------------------------------------------------- runner
# Each case runs in its OWN bash process. (Inside "( ... ) || rc=$?" bash
# disables errexit for the whole subshell, so only the last assertion of a
# case would count; a separate process keeps every assertion binding.)
if [[ "${1:-}" == --case ]]; then
  set -Eeuo pipefail
  T="$3"; u_env; "$2"; exit 0
fi
cases=()
while IFS= read -r fn; do cases+=("$fn"); done < <(declare -F | awk '{print $3}' | grep '^u_' | grep -vE '^u_env$')
for fn in "${cases[@]}"; do
  T="$(mktemp -d /tmp/slu.XXXXXXXX)"; chmod 700 -- "$T"; : >"$T/case.log"
  rc=0; bash "$0" --case "$fn" "$T" >>"$T/case.log" 2>&1 || rc=$?
  if ((rc == 0)); then t_record "$fn" PASS "${fn#u_}"; else t_record "$fn" FAIL "${fn#u_}"; sed 's/^/      | /' -- "$T/case.log" | tail -n 8; fi
  [[ "$T" == /tmp/slu.* ]] && rm -r --one-file-system -- "$T"
done
t_summary
