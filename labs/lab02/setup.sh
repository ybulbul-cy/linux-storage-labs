#!/usr/bin/env bash
# LAB02 setup — 512 MiB image, GPT written into the image file, loop with partition child
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab02
sl_parse_common_args "$@"
sl_lab_begin setup root
sl_build_partition 512
sl_info "LAB-02 setup done: image=$SL_B_IMG loop=$SL_B_LOOP part=$SL_B_PART"
