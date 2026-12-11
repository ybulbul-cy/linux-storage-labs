#!/usr/bin/env bash
# LAB05 setup — owner/group/mode, umask and ACL with throw-away numeric IDs (no accounts created)
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab05
sl_parse_common_args "$@"
sl_lab_begin setup root acl
sl_build_mounted 512 rw,nodev,nosuid,noexec
mnt="$SL_B_MNT"
if [[ "$SL_DRY_RUN" == 1 ]]; then
  printf '[dry-run] would pick 3 random unused UIDs and 2 GIDs, create private/shared/acl dirs, test umask and ACLs\n' >&2
  exit 0
fi
# Three people and two groups that exist only as numbers: nothing is added
# to /etc/passwd or /etc/group, and the IDs are random and unused.
ua="$(sl_free_id uid)"; ub="$(sl_free_id uid)"; uc="$(sl_free_id uid)"
ga="$(sl_free_id gid)"; gs="$(sl_free_id gid)"
[[ "$(printf '%s\n' "$ua" "$ub" "$uc" | sort -u | wc -l)" == 3 && "$ga" != "$gs" ]] || sl_die "$SL_E_CMD" "ID collision, re-run"
for k in ua ub uc ga gs; do sl_fact_set "$k" "${!k}"; done

chmod 0755 -- "$mnt"
install -d -m 0700 -o "$ua" -g "$ga" -- "$mnt/private"
install -d -m 2770 -o "$ua" -g "$gs" -- "$mnt/shared"        # setgid: new files inherit group gs
install -m 0644 -o "$ua" -g "$ga" /dev/null "$mnt/public.txt"
printf 'readable by everyone\n' >"$mnt/public.txt"
install -d -m 0700 -o "$ua" -g "$ga" -- "$mnt/acl"
install -m 0600 -o "$ua" -g "$ga" /dev/null "$mnt/acl/doc.txt"

# umask: the same create call gives different modes.
sl_as_in "$mnt" "$ua" "$ga" "$gs" sh -c 'umask 027; : >shared/u027; umask 077; : >shared/u077'
sl_as_in "$mnt" "$ub" "$ub" "$gs" sh -c 'umask 007; : >shared/from-b'
sl_fact_str mode_u027 "$(stat -c %a -- "$mnt/shared/u027")"
sl_fact_str mode_u077 "$(stat -c %a -- "$mnt/shared/u077")"
sl_fact_str group_from_b "$(stat -c %g -- "$mnt/shared/from-b")"

# ACL: give C read+search on acl/ and read on acl/doc.txt, nothing else.
if setfacl -m "u:$uc:rx" -- "$mnt/acl" && setfacl -m "u:$uc:r" -- "$mnt/acl/doc.txt"; then
  sl_fact_str acl "available"
else
  sl_fact_str acl "unavailable"
fi
sl_info "LAB-05 setup done: A=$ua B=$ub C=$uc groups ga=$ga gs=$gs (numeric only)"
