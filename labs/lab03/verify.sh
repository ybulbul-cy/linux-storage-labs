#!/usr/bin/env bash
# LAB03 verify — blkid shows ext4 with exactly the label/UUID we registered
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab03
sl_parse_common_args "$@"
sl_lab_begin verify root
sl_verify_header
part="$(sl_fact_get part)"
sl_check_block_source "$part"
fsres="$(sl_reg_read | jq -c --arg d "$part" '.resources[]|select(.kind=="filesystem" and .device==$d)')"
exp_uuid="$(jq -r .uuid <<<"$fsres")"; exp_label="$(jq -r .label <<<"$fsres")"
bl="$(sl_q blkid -p -o export -- "$part")"
get() { sed -n "s/^$1=//p" <<<"$bl"; }
sl_expect "blkid TYPE" ext4 "$(get TYPE)"
sl_expect "blkid LABEL equals registry" "$exp_label" "$(get LABEL)"
sl_expect "blkid UUID equals registry" "$exp_uuid" "$(get UUID)"
hdr="$(sl_q dumpe2fs -h -- "$part" 2>/dev/null)"
bs="$(sed -n 's/^Block size: *//p' <<<"$hdr")"; ic="$(sed -n 's/^Inode count: *//p' <<<"$hdr")"
bc="$(sed -n 's/^Block count: *//p' <<<"$hdr")"; st="$(sed -n 's/^Filesystem state: *//p' <<<"$hdr")"
sl_report "   dumpe2fs: block size=$bs block count=$bc inode count=$ic state=$st"
sl_expect "filesystem state is clean" clean "$st"
sl_expect "superblock magic is ext2/3/4 (0xEF53)" 0xEF53 "$(sed -n 's/^Filesystem magic number: *//p' <<<"$hdr")"
sl_expect "superblock UUID equals registry" "$exp_uuid" "$(sed -n 's/^Filesystem UUID: *//p' <<<"$hdr")"
sl_expect_true "inode table exists (inode count > 0)" test "${ic:-0}" -gt 0
sl_expect "filesystem is not mounted anywhere" "" "$(sl_mounts_of "$part")"
sl_verify_finish
