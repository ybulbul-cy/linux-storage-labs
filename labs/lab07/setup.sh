#!/usr/bin/env bash
# LAB07 setup — grow the LV and ext4 online within free extents; capacity/inodes before and after; never shrink
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab07
sl_parse_common_args "$@"
sl_lab_begin setup root lvm
sl_build_lvm 1024 400M
[[ "$SL_DRY_RUN" == 1 ]] && { sl_lv_extend "$SL_B_LVPATH" +200M; sl_fs_grow_online "$SL_B_LVPATH" "$SL_B_MNT"; exit 0; }
mnt="$SL_B_MNT"; lvp="$SL_B_LVPATH"
install -d -m 0750 -- "$mnt/data"
for n in 1 2 3 4 5; do head -c $((n * 262144)) /dev/urandom >"$mnt/data/part$n.bin"; done
man="$SL_WORKDIR/manifest-$(sl_token 4).sha256"; ( set -o noclobber; sl_manifest "$mnt/data" >"$man" ); chmod 600 -- "$man"; sl_register_file "$man"
sl_fact_str manifest "$man"
snap() {  # prefix: LV bytes, fs size bytes, inode total
  sl_fact_set "${1}_lv_b" "$(sl_lv_size_b "$SL_B_LOOP" "$SL_B_VG" "$SL_B_LV")"
  sl_fact_set "${1}_fs_b" "$(sl_q df -B1 --output=size -- "$mnt" | tail -n1 | tr -d ' ')"
  sl_fact_set "${1}_inodes" "$(sl_q df --output=itotal -- "$mnt" | tail -n1 | tr -d ' ')"
  sl_fact_str "${1}_df" "$(sl_q df -h -- "$mnt" | tail -n1) | $(sl_q df -i -- "$mnt" | tail -n1)"
}
snap before
rc=0; ( sl_lv_extend "$lvp" -100M ) >/dev/null 2>&1 || rc=$?; sl_fact_set shrink_rc "$rc"
rc=0; ( sl_lv_extend "$lvp" +4096M ) >/dev/null 2>&1 || rc=$?; sl_fact_set overfree_rc "$rc"
sl_lv_extend "$lvp" +200M
sl_fs_grow_online "$lvp" "$mnt"
snap after
sl_info "LAB-07 setup done: $lvp grown by 200 MiB, ext4 grown online at $mnt"
