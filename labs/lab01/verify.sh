#!/usr/bin/env bash
# LAB01 verify — read-only: lsblk/findmnt/df/du/df -i agree and are explained
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab01
sl_parse_common_args "$@"
sl_lab_begin verify user
sl_verify_header
obs="$(sl_fact_get obs)"
sl_assert_in_workdir "$obs"

fm="$(findmnt -J -o SOURCE,TARGET,FSTYPE -T "$SL_WORKDIR")"
fm_src="$(jq -r '.filesystems[0].source' <<<"$fm")"
fm_tgt="$(jq -r '.filesystems[0].target' <<<"$fm")"
fm_type="$(jq -r '.filesystems[0].fstype' <<<"$fm")"
read -r df_src df_tgt < <(df --output=source,target -- "$SL_WORKDIR" | tail -n1)
sl_report "   findmnt -T workdir: source=$fm_src target=$fm_tgt fstype=$fm_type"
sl_expect "findmnt and df name the same mount source" "$fm_src" "$df_src"
sl_expect "findmnt and df name the same mount target" "$fm_tgt" "$df_tgt"

read -r blocks frsize < <(stat -f -c '%b %S' -- "$SL_WORKDIR")
df_size="$(df -B1 --output=size -- "$SL_WORKDIR" | tail -n1 | tr -d ' ')"
sl_expect "df size equals statfs f_blocks*f_frsize" "$((blocks * frsize))" "$df_size"

if [[ "$fm_src" == /dev/* && -b "$fm_src" ]]; then
  lt="$(lsblk -J -b -o PATH,TYPE,SIZE -- "$fm_src" | jq -r '.blockdevices[0].type')"
  sl_report "   lsblk: $fm_src is TYPE=$lt (block device behind the workdir filesystem)"
  sl_expect_true "lsblk knows the block device behind the workdir mount" test -n "$lt"
else
  sl_pass "workdir filesystem has no block source ($fm_src): virtual FS noted"
fi

app="$(du --apparent-size -B1 -- "$obs/sparse.bin" | cut -f1)"
alloc="$(du -B1 -- "$obs/sparse.bin" | cut -f1)"
sl_report "   sparse.bin: apparent=$app bytes, allocated=$alloc bytes"
sl_expect "sparse file apparent size is 64 MiB (MiB = 1048576 B)" "67108864" "$app"
sl_expect_true "sparse file allocates < 1 MiB on disk (du counts blocks)" test "$alloc" -lt 1048576
dalloc="$(du -B1 -- "$obs/dense.bin" | cut -f1)"
sl_expect_true "dense file allocates >= 4 MiB" test "$dalloc" -ge 4194304

nfiles="$(find "$obs/many" -type f | wc -l)"
sl_expect "200 empty files exist" "$(sl_fact_get many_files)" "$nfiles"
ninodes="$(du --inodes -s -- "$obs/many" | cut -f1)"
sl_expect "du --inodes counts 200 files + 1 directory" "201" "$ninodes"
manyblocks="$(du -B1 -s -- "$obs/many" | cut -f1)"
sl_report "   many/: inodes=$ninodes, allocated=$manyblocks bytes (only the directory blocks)"
read -r itot iused < <(df --output=itotal,iused -- "$SL_WORKDIR" | tail -n1)
sl_report "   df -i: inodes total=$itot used=$iused"
if [[ "$itot" =~ ^[0-9]+$ ]] && (( itot > 0 )); then
  sl_expect_true "df -i reports inode usage below the total" test "$iused" -lt "$itot"
else
  sl_pass "filesystem reports no fixed inode table ($itot); noted"
fi
sl_verify_finish
