#!/usr/bin/env bash
# LAB03 setup — ext4 with a random label and UUID on the lab partition only
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab03
sl_parse_common_args "$@"
sl_lab_begin setup root
sl_build_ext4 512
sl_info "LAB-03 setup done: ext4 label=$SL_B_LABEL uuid=$SL_B_UUID on $SL_B_PART"
