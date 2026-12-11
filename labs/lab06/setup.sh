#!/usr/bin/env bash
# LAB06 setup — LVM on a second 1024 MiB image: PV, VG and LV with random names, ext4, mounted in the lab
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab06
sl_parse_common_args "$@"
sl_lab_begin setup root lvm
sl_build_lvm 1024 400M
[[ "$SL_DRY_RUN" == 1 ]] && exit 0
head -c 2097152 /dev/urandom >"$SL_B_MNT/sample.bin"
sl_fact_str sample_sha "$(sha256sum -- "$SL_B_MNT/sample.bin" | cut -d' ' -f1)"
sl_info "LAB-06 setup done: $SL_B_LVPATH on PV $SL_B_LOOP mounted at $SL_B_MNT"
