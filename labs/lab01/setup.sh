#!/usr/bin/env bash
# LAB01 setup — read-only discovery: build a small observation set inside the workdir
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab01
sl_parse_common_args "$@"
sl_lab_begin setup user

obs="$SL_WORKDIR/obs-$(sl_token 4)"
sl_do mkdir -m 700 -- "$obs"
sl_register_tree "$obs"
# A sparse file: large apparent size, almost no allocated blocks (df vs du).
sl_do truncate -s 64M -- "$obs/sparse.bin"
# A dense file: 4 MiB of real data blocks.
sl_do sh -c 'head -c 4194304 /dev/urandom >"$1"' sh "$obs/dense.bin"
# 200 empty files: they cost inodes, not data blocks (df -i).
sl_do mkdir -m 700 -- "$obs/many"
if [[ "$SL_DRY_RUN" != 1 ]]; then
  for n in $(seq 1 200); do : >"$obs/many/e$n"; done
fi
sl_fact_str obs "$obs"
sl_fact_set many_files 200
sl_info "LAB-01 setup done (read-only lab: nothing on any block device was changed)"
