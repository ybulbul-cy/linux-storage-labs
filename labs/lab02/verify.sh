#!/usr/bin/env bash
# LAB02 verify — partition table read from the image; lsblk shows the child of OUR loop
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab02
sl_parse_common_args "$@"
sl_lab_begin verify root
sl_verify_header
img="$(sl_fact_get image)"; loop="$(sl_fact_get loop)"; part="$(sl_fact_get part)"
sl_check_image "$(sl_image_res "$img")"
sl_check_loop "$(sl_find_loop_res "$loop")" && sl_pass "loop $loop is backed by our image (path+inode+device match)"

size="$(stat -c %s -- "$img")"
sl_expect "image size is 512 MiB = 536870912 bytes (not 512 MB = 512000000)" 536870912 "$size"

tbl="$(sl_q sgdisk -p -- "$img")"
sl_report "   sgdisk -p (read from the image file):"; while IFS= read -r l; do sl_report "     $l"; done < <(tail -n 3 <<<"$tbl")
nparts="$(awk '/^Number/{f=1;next} f&&NF{c++} END{print c+0}' <<<"$tbl")"
sl_expect "image holds exactly one GPT partition" 1 "$nparts"
start="$(awk '/^Number/{f=1;next} f&&NF{print $2; exit}' <<<"$tbl")"
sl_expect "partition starts at sector 2048 (1 MiB alignment)" 2048 "$start"
code="$(awk '/^Number/{f=1;next} f&&NF{print $6; exit}' <<<"$tbl")"
sl_expect "partition type code is 8300 (Linux filesystem)" 8300 "$code"
pname="$(awk '/^Number/{f=1;next} f&&NF{print $7; exit}' <<<"$tbl")"
sl_expect "partition name matches the random name we wrote" "$(sl_fact_get part_name)" "$pname"

lj="$(sl_q lsblk -J -b -o NAME,PATH,TYPE,PKNAME,SIZE,LOG-SEC,PHY-SEC -- "$loop")"
child="$(jq -r '.blockdevices[0].children[0].path // empty' <<<"$lj")"
sl_expect "lsblk -J shows the partition as child of our loop" "$part" "$child"
sl_expect "child type is part" part "$(jq -r '.blockdevices[0].children[0].type' <<<"$lj")"
sl_expect "child's parent kernel name is our loop" "${loop#/dev/}" "$(jq -r '.blockdevices[0].children[0].pkname' <<<"$lj")"
csize="$(jq -r '.blockdevices[0].children[0].size' <<<"$lj")"
info="$(sl_q sgdisk -i 1 -- "$img")"
fs="$(sed -n 's/^First sector: \([0-9]*\).*/\1/p' <<<"$info")"; ls_="$(sed -n 's/^Last sector: \([0-9]*\).*/\1/p' <<<"$info")"
sl_expect "kernel partition size equals table size ((last-first+1)*512)" "$(( (ls_ - fs + 1) * 512 ))" "$csize"
guid="$(sed -n 's/^Partition unique GUID: //p' <<<"$info" | tr '[:upper:]' '[:lower:]')"
# blkid -p probes the partition device itself (lsblk's PARTUUID needs udev).
sl_expect "PARTUUID probed on the partition device equals the GUID in the image" "$guid" "$(sl_q blkid -p -s PART_ENTRY_UUID -o value -- "$part")"
sl_report "   sectors: logical=$(jq -r '.blockdevices[0]."log-sec"' <<<"$lj") physical=$(jq -r '.blockdevices[0]."phy-sec"' <<<"$lj")"
sl_check_partition "$(sl_reg_read | jq -c --arg d "$part" '.resources[]|select(.kind=="partition" and .device==$d)')" && sl_pass "registry ownership chain image->loop->partition verified"
sl_verify_finish
