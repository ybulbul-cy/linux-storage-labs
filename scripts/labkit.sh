#!/usr/bin/env bash
# LAB NOTEBOOK — Linux Storage Labs: lab lifecycle + shared lab builders.
# Sourced after common.sh by labs/labNN/*.sh.

# shellcheck disable=SC2034  # SL_B_* outputs are consumed by the lab scripts
if [[ -n "${_SL_LABKIT_LOADED:-}" ]]; then return 0; fi
_SL_LABKIT_LOADED=1

readonly SL_CORE_TOOLS=(jq losetup lsblk findmnt blkid sgdisk partprobe mkfs.ext4 e2fsck dumpe2fs
  resize2fs mount umount truncate stat sha256sum tar setpriv realpath base32 flock)
readonly SL_LVM_TOOLS=(pvcreate vgcreate lvcreate lvextend lvremove vgremove pvremove pvs vgs lvs dmsetup)
readonly SL_ACL_TOOLS=(setfacl getfacl)

sl_dm_available() {
  [[ -c /dev/mapper/control ]] && grep -qw device-mapper /proc/devices 2>/dev/null && dmsetup version >/dev/null 2>&1
}

# Hold an exclusive lock on the workdir for this phase.
sl_lock_workdir() {
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  exec 9<"$SL_WORKDIR" || sl_die "$SL_E_SAFETY" "cannot open workdir for locking"
  flock -n 9 || sl_die "$SL_E_SAFETY" "another phase is running on $SL_WORKDIR"
}

# phase: setup|verify|cleanup ; needs: root|user ; extra: lvm|acl|""
sl_lab_begin() {
  local phase="$1" needs="$2" extra="${3:-}"
  sl_need_cmd "${SL_CORE_TOOLS[@]}"
  case "$extra" in
    lvm) sl_need_cmd "${SL_LVM_TOOLS[@]}" ;;
    acl) sl_need_cmd "${SL_ACL_TOOLS[@]}" ;;
  esac
  [[ "$needs" == root ]] && sl_require_root
  case "$phase" in
    setup)
      sl_require_confirm
      if [[ "$extra" == lvm && "$SL_DRY_RUN" != 1 ]] && ! sl_dm_available; then
        sl_die "$SL_E_ARGS" "missing prerequisite: kernel device-mapper (/dev/mapper/control); LVM labs need a VM kernel with dm_mod"
      fi
      sl_set_workdir "${SL_ARG_WORKDIR:-}"
      if [[ "$SL_DRY_RUN" != 1 ]]; then
        local free_b; free_b="$(df -B1 --output=avail -- "$(sl_base_existing)" | tail -n1 | tr -d ' ')"
        (( free_b >= SL_MIN_FREE_BYTES )) || sl_die "$SL_E_ARGS" "need >= 3 GiB free under the lab base (have $free_b bytes)"
      fi
      sl_reg_init "$SL_LAB"
      sl_lock_workdir ;;
    verify|cleanup)
      [[ -n "${SL_ARG_WORKDIR:-}" ]] || sl_die "$SL_E_ARGS" "--workdir is required for $phase"
      [[ "$phase" == cleanup ]] && sl_require_confirm
      sl_set_workdir "$SL_ARG_WORKDIR"
      if [[ "$SL_DRY_RUN" == 1 ]] && ! sl_reg_exists; then
        printf '[dry-run] %s %s would validate %s and %s\n' "$SL_LAB" "$phase" "$(sl_reg_file)" \
          "$([[ $phase == verify ]] && echo 'run read-only checks' || echo 'reverse registered resources')" >&2
        exit 0
      fi
      if [[ "$phase" == verify ]]; then
        sl_reg_open
        [[ "$SL_REG_LAB" == "$SL_LAB" ]] || sl_die "$SL_E_ARGS" "workdir belongs to $SL_REG_LAB, not $SL_LAB"
        sl_lock_workdir
      else
        if sl_reg_exists; then sl_lock_workdir; fi
      fi ;;
    *) sl_die "$SL_E_ARGS" "bad phase" ;;
  esac
}

sl_base_existing() { local b; b="$(sl_base)"; while [[ ! -d "$b" ]]; do b="$(dirname -- "$b")"; done; printf '%s' "$b"; }

# --------------------------------------------------------------- facts
# Small JSON facts file inside the workdir. Parsed with jq, never sourced.
sl_facts_file() { printf '%s/facts.json' "$SL_WORKDIR"; }
sl_fact_set() {  # key json-value
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  local f tmp; f="$(sl_facts_file)"
  if [[ ! -e "$f" ]]; then
    ( set -o noclobber; printf '{}\n' >"$f" ); chmod 600 -- "$f"; sl_register_file "$f"
  fi
  _sl_facts_check
  tmp="$(mktemp -- "$SL_WORKDIR/.facts.XXXXXXXX")"
  jq --arg k "$1" --argjson v "$2" '.[$k]=$v' -- "$f" >"$tmp"
  chmod 600 -- "$tmp"; mv -f -- "$tmp" "$f"
}
sl_fact_str() { sl_fact_set "$1" "$(jq -nc --arg v "$2" '$v')"; }
_sl_facts_check() {
  local f; f="$(sl_facts_file)"
  [[ -f "$f" && ! -L "$f" ]] || sl_die "$SL_E_SAFETY" "facts file missing or symlink"
  [[ "$(stat -c '%u %a' -- "$f")" == "$(id -u) 600" ]] || sl_die "$SL_E_SAFETY" "facts file must be owned by caller, mode 600"
  jq -e 'type=="object"' -- "$f" >/dev/null 2>&1 || sl_die "$SL_E_SAFETY" "facts file malformed"
}
sl_fact_get() { _sl_facts_check; jq -r --arg k "$1" '.[$k] // empty | if type=="string" then . else tojson end' -- "$(sl_facts_file)"; }

# ------------------------------------------------------------- builders
# LAB-02 base: 512 MiB image with one GPT partition, attached to a loop.
sl_build_partition() {
  local size="${1:-512}" img loop part pname
  pname="p$(sl_token 5)"
  img="$(sl_image_create "$size")"
  sl_image_partition_gpt "$img" "$pname"
  loop="$(sl_loop_attach "$img")"
  part="$(sl_loop_partitions "$loop" 1)"
  sl_fact_str image "$img"; sl_fact_str loop "$loop"; sl_fact_str part "$part"; sl_fact_str part_name "$pname"
  sl_fact_set image_mib "$size"
  SL_B_IMG="$img" SL_B_LOOP="$loop" SL_B_PART="$part"
}

# LAB-03 base: + ext4 with random label.
sl_build_ext4() {
  local size="${1:-512}"; shift || true
  sl_build_partition "$size"
  local label uuid
  label="f$(sl_token 6)"
  uuid="$(sl_mkfs_ext4 "$SL_B_PART" "$label" "$@")"
  sl_fact_str fs_label "$label"; sl_fact_str fs_uuid "$uuid"
  SL_B_LABEL="$label" SL_B_UUID="$uuid"
}

# LAB-04 base: + mounted at a random dir inside the workdir.
sl_build_mounted() {
  local size="${1:-512}" opts="${2:-rw,nodev,nosuid,noexec}"; shift 2 || true
  sl_build_ext4 "$size" "$@"
  local mnt; mnt="$SL_WORKDIR/m-$(sl_token 5)"
  sl_mkdir "$mnt"
  sl_mount "$SL_B_PART" "$mnt" "$opts"
  sl_fact_str mnt "$mnt"
  SL_B_MNT="$mnt"
}

# Random UID/GID in a high range that no account or group on this host uses.
sl_free_id() {
  local kind="$1" id n
  for n in 1 2 3 4 5 6 7 8 9 10; do
    id=$(( 300000 + $(od -An -N3 -tu4 /dev/urandom | tr -d ' ') % 600000 ))
    if [[ "$kind" == uid ]]; then getent passwd "$id" >/dev/null || { printf '%s' "$id"; return 0; }
    else getent group "$id" >/dev/null || { printf '%s' "$id"; return 0; }; fi
    : "$n"
  done
  sl_die "$SL_E_CMD" "could not find a free $kind"
}

# Run a command as an arbitrary numeric uid/gid with no capabilities, with
# its working directory set to DIR (as root) first. Relative paths then
# resolve from DIR, so the 0700 workdir above it never has to be opened up.
sl_as_in() {  # dir uid gid groups(csv or -) cmd...
  local d="$1" u="$2" g="$3" grp="$4"; shift 4
  sl_assert_in_workdir "$d"
  local gargs=(--clear-groups)
  [[ "$grp" != - ]] && gargs=(--groups "$grp")
  ( cd -- "$d" && setpriv --reuid "$u" --regid "$g" "${gargs[@]}" --inh-caps=-all --bounding-set=-all --no-new-privs -- "$@" )
}

# Plain (non-storage) file operations inside the workdir: dry-run aware.
sl_do() {
  if [[ "$SL_DRY_RUN" == 1 ]]; then printf '[dry-run] would run: %s\n' "$(sl_quote "$@")" >&2; return 0; fi
  "$@"
}

# Without a running udev, let LVM/device-mapper create /dev nodes itself
# instead of waiting for udev events that never come.
if [[ ! -S /run/udev/control ]]; then export DM_DISABLE_UDEV=1; fi

# LAB-06/07 base: a second image used whole as one PV, a VG and an LV with
# random names, ext4 on the LV, mounted inside the workdir.
sl_build_lvm() {  # image_mib lv_size
  local size="${1:-1024}" lvsize="${2:-400M}" img loop vg lv label uuid mnt
  vg="g$(sl_token 6)"; lv="v$(sl_token 5)"; label="f$(sl_token 6)"
  img="$(sl_image_create "$size")"
  loop="$(sl_loop_attach "$img")"
  sl_pv_create "$loop"
  sl_vg_create "$vg" "$loop"
  sl_lv_create "$vg" "$lv" "$lvsize"
  uuid="$(sl_mkfs_ext4 "/dev/$vg/$lv" "$label")"
  mnt="$SL_WORKDIR/m-$(sl_token 5)"; sl_mkdir "$mnt"
  sl_mount "/dev/$vg/$lv" "$mnt" rw,nodev,nosuid,noexec
  sl_fact_str image "$img"; sl_fact_str loop "$loop"; sl_fact_str vg "$vg"; sl_fact_str lv "$lv"
  sl_fact_str lv_path "/dev/$vg/$lv"; sl_fact_str fs_label "$label"; sl_fact_str fs_uuid "$uuid"; sl_fact_str mnt "$mnt"
  SL_B_IMG="$img" SL_B_LOOP="$loop" SL_B_VG="$vg" SL_B_LV="$lv" SL_B_LVPATH="/dev/$vg/$lv" SL_B_MNT="$mnt" SL_B_UUID="$uuid" SL_B_LABEL="$label"
}

# Read-only LVM facts pinned to the lab's own PV (never a host-wide guess).
sl_lv_size_b() { sl_q lvs --devices "$1" --reportformat json --units b --nosuffix -o lv_name,vg_name,lv_size | jq -r --arg v "$2" --arg n "$3" '.report[0].lv[] | select(.vg_name==$v and .lv_name==$n) | .lv_size'; }
