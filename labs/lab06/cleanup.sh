#!/usr/bin/env bash
# LAB06 cleanup — reverse every resource this run registered, newest first.
# Unregistered resources are never touched; a busy mount is never forced.
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab06
sl_parse_common_args "$@"
sl_lab_begin cleanup root
sl_cleanup_all
