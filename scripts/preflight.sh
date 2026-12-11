#!/usr/bin/env bash
# preflight.sh — read-only environment check. Changes nothing on storage.
#
#   ./scripts/preflight.sh [--lab labNN] --confirm-disposable-vm [--allow-container-in-vm]
#
# Exit: 0 ready, 2 missing prerequisite / bad args, 3 refused (environment
# not confirmed or not a VM).
set -Eeuo pipefail
# shellcheck source=common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/common.sh"
# shellcheck source=labkit.sh
source "$SL_ROOT/scripts/labkit.sh"

LAB=""
ALLOW_CIV=0
QUIET=0
while (($#)); do
  case "$1" in
    --lab) (($# >= 2)) || sl_die "$SL_E_ARGS" "--lab needs a value"; LAB="$2"; shift 2 ;;
    --confirm-disposable-vm) SL_CONFIRMED=1; shift ;;
    --allow-container-in-vm) ALLOW_CIV=1; shift ;;
    --quiet) QUIET=1; shift ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    /dev/*|--device*|--disk*) sl_die "$SL_E_SAFETY" "raw block devices are never accepted: $1" ;;
    *) sl_die "$SL_E_ARGS" "unknown argument: $1" ;;
  esac
done
if [[ -n "$LAB" && ! "$LAB" =~ ^lab0[1-9]$ ]]; then sl_die "$SL_E_ARGS" "bad lab id: $LAB"; fi

out() { ((QUIET)) || printf '%s\n' "$*"; }
ver() { local v; v="$("$@" 2>&1 | sed -n 1p)" || true; printf '%s' "${v:-unknown}"; }

out "== preflight (LAB NOTEBOOK storage labs v$SL_VERSION) $(sl_now)"
# shellcheck disable=SC1091
out "distro : $(. /etc/os-release && printf '%s' "$PRETTY_NAME")"
out "kernel : $(uname -r) ($(uname -m))"
out "bash   : ${BASH_VERSION}"
for t in util-linux:lsblk e2fsprogs:mkfs.ext4 gdisk:sgdisk parted:partprobe lvm2:lvm acl:setfacl jq:jq tar:tar; do
  pkg="${t%%:*}" bin="${t#*:}"
  if command -v -- "$bin" >/dev/null 2>&1; then
    case "$bin" in
      mkfs.ext4) v="$(mkfs.ext4 -V 2>&1 | sed -n 1p)" ;;
      sgdisk) v="$(ver sgdisk --version)" ;;
      lvm) v="$(lvm version 2>/dev/null | sed -n "s/^ *LVM version: *//p" | sed -n 1p)" ;;
      *) v="$(ver "$bin" --version)" ;;
    esac
    out "tool   : $pkg ($bin) — $v"
  else
    out "tool   : $pkg ($bin) — MISSING"
  fi
done

need=("${SL_CORE_TOOLS[@]}")
case "$LAB" in
  lab06|lab07) need+=("${SL_LVM_TOOLS[@]}") ;;
  lab05|lab08) need+=("${SL_ACL_TOOLS[@]}") ;;
  "") need+=("${SL_LVM_TOOLS[@]}" "${SL_ACL_TOOLS[@]}") ;;
esac
missing=()
for c in "${need[@]}"; do command -v -- "$c" >/dev/null 2>&1 || missing+=("$c"); done

# Kernel features (read-only probes).
loop_ok=0; [[ -c /dev/loop-control ]] && loop_ok=1
ext4_ok=0; grep -qw ext4 /proc/filesystems && ext4_ok=1
dm_ok=0; sl_dm_available && dm_ok=1
out "kernel : loop=$loop_ok ext4=$ext4_ok device-mapper=$dm_ok"

# Space under the lab base.
base="$(sl_base)"
probe="$(sl_base_existing)"
free_b="$(df -B1 --output=avail -- "$probe" | tail -n1 | tr -d ' ')"
out "space  : $((free_b / 1024 / 1024)) MiB free at $probe (need >= 3072 MiB) — base $base"

# Privilege.
if [[ "$(id -u)" == 0 ]]; then priv="root"; elif sudo -n true 2>/dev/null; then priv="sudo (non-interactive)"; else priv="none"; fi
out "privs  : $priv"

# Virtualisation hints (not proof).
virt_v="unknown" virt_c="unknown"
if command -v systemd-detect-virt >/dev/null 2>&1; then
  virt_v="$(systemd-detect-virt -v 2>/dev/null || true)"; virt_c="$(systemd-detect-virt -c 2>/dev/null || true)"
else
  grep -qw hypervisor /proc/cpuinfo && virt_v="hypervisor-flag" || virt_v="none"
  [[ -f /.dockerenv || -f /run/.containerenv ]] && virt_c="container-marker" || virt_c="none"
fi
out "virt   : vm=${virt_v:-none} container=${virt_c:-none}"

rc=0
if ((${#missing[@]})); then out "RESULT : missing tools: ${missing[*]}"; rc=$SL_E_ARGS; fi
((loop_ok && ext4_ok)) || { out "RESULT : kernel lacks loop or ext4"; rc=$SL_E_ARGS; }
if [[ "$LAB" == lab06 || "$LAB" == lab07 ]] && ((dm_ok == 0)); then
  out "RESULT : $LAB needs kernel device-mapper, not available here"; rc=$SL_E_ARGS
fi
if (( free_b < SL_MIN_FREE_BYTES )); then out "RESULT : less than 3 GiB free"; rc=$SL_E_ARGS; fi
if [[ "$LAB" != lab01 && "$priv" == none && -n "$LAB" ]]; then out "RESULT : $LAB needs root (sudo)"; rc=$SL_E_ARGS; fi
((rc == 0)) || exit "$rc"

if [[ "${virt_v:-none}" == none ]]; then
  out "RESULT : REFUSED — no hypervisor detected; never run these labs on a physical machine"; exit "$SL_E_SAFETY"
fi
if [[ "${virt_c:-none}" != none ]] && ((ALLOW_CIV == 0)); then
  out "RESULT : REFUSED — a container was detected inside the VM. Loop devices belong to the VM kernel,"
  out "         but a shared host is possible. Re-run with --allow-container-in-vm only if the whole VM is disposable."
  exit "$SL_E_SAFETY"
fi
if [[ "$SL_CONFIRMED" != 1 ]]; then
  out "RESULT : REFUSED — pass --confirm-disposable-vm to state this is a disposable VM with a fresh snapshot."
  out "         (This flag is an operator promise; the script cannot prove it.)"
  exit "$SL_E_SAFETY"
fi
out "RESULT : READY"
exit 0
