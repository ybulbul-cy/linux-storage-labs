#!/usr/bin/env bash
# LAB04 setup — mount/unmount inside the lab, ro vs rw, a separate fstab copy
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab04
sl_parse_common_args "$@"
sl_lab_begin setup root
etc_sha="absent"; [[ -f /etc/fstab ]] && etc_sha="$(sha256sum -- /etc/fstab | cut -d' ' -f1)"
sl_fact_str etc_fstab_sha "$etc_sha"

sl_build_mounted 512 rw,nodev,nosuid,noexec
mnt="$SL_B_MNT"
# 1) rw: write a file and keep its checksum.
sl_do sh -c 'head -c 65536 /dev/urandom >"$1"' sh "$mnt/note.bin"
[[ "$SL_DRY_RUN" == 1 ]] || sl_fact_str note_sha "$(sha256sum -- "$mnt/note.bin" | cut -d' ' -f1)"

# 2) ro: remount read-only and prove a write is refused by the kernel.
sl_remount "$mnt" ro,nodev,nosuid,noexec
if [[ "$SL_DRY_RUN" != 1 ]]; then
  if err="$(sh -c ': >"$1"' sh "$mnt/ro-probe" 2>&1)"; then
    sl_fact_str ro_write_error "UNEXPECTED: write succeeded on ro mount"
  else
    sl_fact_str ro_write_error "$err"
  fi
fi
sl_remount "$mnt" rw,nodev,nosuid,noexec

# 3) fstab: unmount, render the lab copy, verify it, mount ONE target from it.
sl_unmount_target "$mnt"
tab="$(sl_render_fstab "$SL_B_UUID" "$mnt")"
sl_fact_str fstab_copy "$tab"
if [[ "$SL_DRY_RUN" != 1 ]]; then
  vrc=0; vout="$(sl_q findmnt --verify --tab-file "$tab" 2>&1)" || vrc=$?
  sl_fact_set fstab_verify_rc "$vrc"; sl_fact_str fstab_verify_out "$vout"
fi
sl_mount_from_tab "$tab" "$mnt"
sl_info "LAB-04 setup done: $SL_B_PART mounted ro from lab fstab copy at $mnt"
