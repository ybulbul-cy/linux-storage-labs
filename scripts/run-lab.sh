#!/usr/bin/env bash
# run-lab.sh — run one lab: setup -> verify -> cleanup.
#
#   ./scripts/run-lab.sh labNN --confirm-disposable-vm [--workdir DIR]
#        [--phase all|setup|verify|cleanup] [--keep] [--dry-run]
#        [--allow-container-in-vm]
#
#   --phase all (default) runs setup, verify, cleanup. With --keep it stops
#   after verify so you can explore; clean up later with --phase cleanup.
#   --dry-run prints every planned action and changes nothing.
set -Eeuo pipefail
# shellcheck source=common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/common.sh"
trap 'sl_on_error $LINENO' ERR

(($#)) || { sed -n '2,10p' "$0"; exit "$SL_E_ARGS"; }
LAB="$1"; shift
case "$LAB" in -h|--help) sed -n '2,10p' "$0"; exit 0 ;; /dev/*) sl_die "$SL_E_SAFETY" "raw block devices are never accepted: $LAB" ;; esac
[[ "$LAB" =~ ^lab0[1-9]$ ]] || sl_die "$SL_E_ARGS" "unknown lab: $LAB (expected lab01..lab09)"
LAB_DIR="$SL_ROOT/labs/$LAB"
[[ -d "$LAB_DIR" ]] || sl_die "$SL_E_ARGS" "lab directory missing: $LAB_DIR"

PHASE=all KEEP=0 ALLOW_CIV=0 PASS=()
while (($#)); do
  case "$1" in
    --phase) (($# >= 2)) || sl_die "$SL_E_ARGS" "--phase needs a value"; PHASE="$2"; shift 2 ;;
    --keep) KEEP=1; shift ;;
    --allow-container-in-vm) ALLOW_CIV=1; shift ;;
    --workdir) (($# >= 2)) || sl_die "$SL_E_ARGS" "--workdir needs a value"; PASS+=("$1" "$2"); shift 2 ;;
    --confirm-disposable-vm|--dry-run) PASS+=("$1"); shift ;;
    *) PASS+=("$1"); shift ;;
  esac
done
case "$PHASE" in all|setup|verify|cleanup) ;; *) sl_die "$SL_E_ARGS" "bad --phase: $PHASE" ;; esac
sl_parse_common_args "${PASS[@]}"   # validates; refuses device args

# Preflight gate (read-only). Dry-run reports but does not require confirmation.
pf=(--lab "$LAB" --quiet)
[[ "$SL_CONFIRMED" == 1 ]] && pf+=(--confirm-disposable-vm)
((ALLOW_CIV)) && pf+=(--allow-container-in-vm)
pf_rc=0; "$SL_ROOT/scripts/preflight.sh" "${pf[@]}" || pf_rc=$?
if [[ "$SL_DRY_RUN" == 1 ]]; then
  ((pf_rc == 0)) || sl_warn "preflight would refuse a real run (rc=$pf_rc); continuing in dry-run only"
else
  ((pf_rc == 0)) || sl_die "$pf_rc" "preflight refused (run ./scripts/preflight.sh --lab $LAB for details)"
fi

if [[ "$PHASE" == all || "$PHASE" == setup ]]; then
  [[ -z "$SL_ARG_WORKDIR" ]] && { sl_set_workdir ""; SL_ARG_WORKDIR="$SL_WORKDIR"; }
fi
[[ -n "$SL_ARG_WORKDIR" ]] || sl_die "$SL_E_ARGS" "--workdir is required for --phase $PHASE"

common=(--workdir "$SL_ARG_WORKDIR")
[[ "$SL_CONFIRMED" == 1 ]] && common+=(--confirm-disposable-vm)
[[ "$SL_DRY_RUN" == 1 ]] && common+=(--dry-run)

if [[ "$SL_DRY_RUN" != 1 ]]; then
  install -d -m 700 -- "$SL_ROOT/logs"
  rid="$(basename -- "$SL_ARG_WORKDIR")"
  SL_REPORT_FILE="$SL_ROOT/logs/${LAB}-${rid}-$(date -u +%Y%m%dT%H%M%SZ).report.txt"
  ( set -o noclobber; : >"$SL_REPORT_FILE" ); chmod 600 -- "$SL_REPORT_FILE"
  export SL_REPORT_FILE
fi

run_phase() {
  local ph="$1" rc=0
  sl_info "== $LAB $ph (workdir $SL_ARG_WORKDIR)"
  "$LAB_DIR/$ph.sh" "${common[@]}" || rc=$?
  sl_info "== $LAB $ph exit=$rc"
  return "$rc"
}

final=0
case "$PHASE" in
  setup|verify|cleanup) run_phase "$PHASE" || final=$? ;;
  all)
    run_phase setup || final=$?
    if ((final == 0)); then run_phase verify || final=$?; fi
    if ((KEEP)); then
      sl_info "kept for exploration; clean later: $0 $LAB --phase cleanup --workdir $SL_ARG_WORKDIR --confirm-disposable-vm"
    else
      crc=0; run_phase cleanup || crc=$?
      if ((crc != 0)); then final=$crc; fi
      # Residue check (read-only): nothing of this run may remain.
      if [[ "$SL_DRY_RUN" != 1 && $crc == 0 ]]; then
        if [[ -e "$SL_ARG_WORKDIR" ]]; then sl_warn "residue: workdir still exists"; final=$SL_E_CLEANUP; fi
        if losetup --json --list -O NAME,BACK-FILE 2>/dev/null | jq -e --arg w "$SL_ARG_WORKDIR/" '[.loopdevices[]? | select(."back-file"|startswith($w))] | length>0' >/dev/null 2>&1; then
          sl_warn "residue: loop devices still backed by the workdir"; final=$SL_E_CLEANUP
        fi
        if findmnt -J -o TARGET 2>/dev/null | jq -e --arg w "$SL_ARG_WORKDIR/" '[.. | objects | select(.target? and (.target|startswith($w)))] | length>0' >/dev/null 2>&1; then
          sl_warn "residue: mounts under the workdir"; final=$SL_E_CLEANUP
        fi
      fi
    fi ;;
esac
[[ -n "${SL_REPORT_FILE:-}" ]] && sl_info "report: $SL_REPORT_FILE"
exit "$final"
