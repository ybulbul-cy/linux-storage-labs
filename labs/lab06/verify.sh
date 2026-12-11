#!/usr/bin/env bash
# LAB06 verify — pvs/vgs/lvs show only the lab PV; LV mounted inside the lab
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab06
sl_parse_common_args "$@"
sl_lab_begin verify root lvm
sl_verify_header
f() { sl_fact_get "$1"; }
loop="$(f loop)"; vg="$(f vg)"; lv="$(f lv)"; mnt="$(f mnt)"
pvj="$(sl_q pvs --devices "$loop" --reportformat json -o pv_name,vg_name)"
sl_expect "pvs (pinned to the lab loop) lists exactly one PV" 1 "$(jq '.report[0].pv | length' <<<"$pvj")"
sl_expect "that PV is the lab loop" "$loop" "$(jq -r '.report[0].pv[0].pv_name' <<<"$pvj")"
sl_expect "that PV belongs to the lab VG" "$vg" "$(jq -r '.report[0].pv[0].vg_name' <<<"$pvj")"
vgj="$(sl_q vgs --devices "$loop" --reportformat json -o vg_name,pv_count,lv_count)"
sl_expect "VG has exactly 1 PV" 1 "$(jq -r --arg v "$vg" '.report[0].vg[] | select(.vg_name==$v) | .pv_count' <<<"$vgj")"
sl_expect "VG has exactly 1 LV" 1 "$(jq -r --arg v "$vg" '.report[0].vg[] | select(.vg_name==$v) | .lv_count' <<<"$vgj")"
sl_expect "LV size is 400 MiB" $((400*1024*1024)) "$(sl_lv_size_b "$loop" "$vg" "$lv")"
rc=0; ( sl_check_vg "$(sl_find_vg_res "$vg")" ) >/dev/null 2>&1 || rc=$?
sl_expect "registry check: VG made only of the registered PV, none foreign host-wide" 0 "$rc"
src="$(sl_q findmnt -n -o SOURCE --mountpoint "$mnt")"
sl_expect "LV mounted at the lab mount point" "$(readlink -f -- "$(f lv_path)")" "$(readlink -f -- "$src")"
sl_expect "mount target is inside the workdir" "$SL_WORKDIR/" "${mnt%/*}/"
sl_expect "blkid UUID on the LV equals registry" "$(f fs_uuid)" "$(sl_q blkid -p -s UUID -o value -- "$(f lv_path)")"
sl_expect "sample file checksum unchanged" "$(f sample_sha)" "$(sha256sum -- "$mnt/sample.bin" | cut -d' ' -f1)"
sl_verify_finish
