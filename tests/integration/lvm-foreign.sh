#!/usr/bin/env bash
# TC-09 on real LVM metadata (needs no device-mapper: no LV is ever activated).
# A second loop is added to the lab VG *outside* the library, as another admin
# would. The library must then refuse every LVM mutation and every cleanup
# step until the foreign PV is gone.
set -Eeuo pipefail
R="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$R/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$R/scripts/labkit.sh"
SL_LAB=lab06
step() { printf '%-5s %s\n' "$1" "$2"; [[ "$1" == PASS ]] || FAILED=1; }
FAILED=0
sl_set_workdir ""; sl_reg_init lab06
ia="$(sl_image_create 64)"; la="$(sl_loop_attach "$ia")"
vg="g$(sl_token 6)"
sl_pv_create "$la"; sl_vg_create "$vg" "$la"
rc=0; ( sl_check_vg "$(sl_find_vg_res "$vg")" ) || rc=$?; if [[ $rc == 0 ]]; then step PASS "owned VG $vg on $la accepted"; else step FAIL "owned VG rejected rc=$rc"; fi
ib="$(sl_image_create 64)"; lb="$(sl_loop_attach "$ib")"
# Foreign change, deliberately outside sl_mut (simulates someone else):
pvcreate -q --devices "$lb" -- "$lb"
vgextend -q --devices "$la" --devices "$lb" -- "$vg" "$lb"
before="$(grep -c 'MUTATE lvcreate' -- "$SL_WORKDIR/logs/run.log" || true)"
rc=0; ( sl_check_vg "$(sl_find_vg_res "$vg")" ) 2>/dev/null || rc=$?; if [[ $rc == 3 ]]; then step PASS "VG with foreign PV refused (rc 3)"; else step FAIL "foreign PV not detected rc=$rc"; fi
rc=0; ( sl_lv_create "$vg" "v$(sl_token 5)" 8M ) 2>/dev/null || rc=$?; if [[ $rc == 3 ]]; then step PASS "lvcreate refused before running (rc 3)"; else step FAIL "lvcreate rc=$rc"; fi
after="$(grep -c 'MUTATE lvcreate' -- "$SL_WORKDIR/logs/run.log" || true)"
if [[ "$before" == "$after" ]]; then step PASS "no lvcreate mutator call was made"; else step FAIL "lvcreate was called"; fi
rc=0; ( sl_cleanup_all ) 2>/dev/null || rc=$?; if [[ $rc == 3 ]]; then step PASS "cleanup refused while VG holds a foreign PV (rc 3)"; else step FAIL "cleanup rc=$rc"; fi
n="$(vgs --devices "$la" --devices "$lb" --noheadings -o pv_count -- "$vg" | tr -d ' ')"
if [[ "$n" == 2 ]]; then step PASS "nothing was removed by the refused cleanup (VG still has 2 PVs)"; else step FAIL "VG changed: $n"; fi
# The other admin takes their PV back; then our cleanup must succeed.
vgreduce -q --devices "$la" --devices "$lb" -- "$vg" "$lb"
pvremove -q --devices "$lb" -- "$lb"
rc=0; ( sl_cleanup_all ) || rc=$?; if [[ $rc == 0 ]]; then step PASS "cleanup succeeds once only owned PVs remain"; else step FAIL "cleanup rc=$rc"; fi
if [[ ! -e "$SL_WORKDIR" ]]; then step PASS "workdir removed"; else step FAIL "workdir left"; fi
if losetup -a | grep -qF -- "$SL_WORKDIR/"; then step FAIL "loop left behind"; else step PASS "no loop left for the run"; fi
exit "$FAILED"
