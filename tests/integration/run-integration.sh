#!/usr/bin/env bash
# Integration suite: REAL loop devices, filesystems and mounts, inside the
# disposable VM only. Every resource is created by the labs themselves under
# /var/tmp/storage-lab/<run_id> and removed by their cleanup.
#   sudo ./tests/integration/run-integration.sh --confirm-disposable-vm [--allow-container-in-vm]
set -uo pipefail
# shellcheck source=../lib.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/lib.sh"
R="$T_ROOT"; CONF=() ; ALLOW=()
for a in "$@"; do case "$a" in
  --confirm-disposable-vm) CONF=(--confirm-disposable-vm) ;;
  --allow-container-in-vm) ALLOW=(--allow-container-in-vm) ;;
  *) echo "unknown arg $a"; exit 2 ;; esac; done
((${#CONF[@]})) || { echo "refusing: pass --confirm-disposable-vm (inside a disposable VM only)"; exit 3; }
BASE=/var/tmp/storage-lab
LOG="$R/logs/integration-$(date -u +%Y%m%dT%H%M%SZ).log"; mkdir -p -- "$R/logs"; : >"$LOG"; chmod 600 -- "$LOG"
rid() { head -c 10 /dev/urandom | base32 | tr -d '=' | tr '[:upper:]' '[:lower:]'; }
run() { printf '\n$ %s\n' "$*" >>"$LOG"; "$@" >>"$LOG" 2>&1; }
lab() { run "$R/scripts/run-lab.sh" "$@" "${CONF[@]}" "${ALLOW[@]}"; }
phase() { local l="$1" p="$2" w="$3"; shift 3; run "$R/labs/$l/$p.sh" --workdir "$w" "${CONF[@]}" "$@"; }
fact() { jq -r --arg k "$2" '.[$k]' -- "$1/facts.json"; }
no_residue() { ! losetup -a 2>/dev/null | grep -qF -- "$BASE/" && ! findmnt -rn -o TARGET | grep -qF -- "$BASE/" && [[ -z "$(ls -A -- "$BASE" 2>/dev/null)" ]]; }
check() { local id="$1" desc="$2"; shift 2; if "$@"; then t_record "$id" PASS "$desc"; else t_record "$id" FAIL "$desc"; fi; }

# ---- preflight (FR-04)
run "$R/scripts/preflight.sh" "${CONF[@]}" "${ALLOW[@]}"; check I-PF-READY "preflight READY with confirmation" test $? -eq 0
rc=0; run "$R/scripts/preflight.sh" "${ALLOW[@]}" || rc=$?; check I-PF-NOCONF "preflight refuses without confirmation (rc 3)" test "$rc" -eq 3

# ---- every lab end to end (TC-14)
for n in 1 2 3 4 5 6 7 8 9; do
  rc=0; lab "lab0$n" || rc=$?
  if [[ $rc == 2 ]] && [[ $n == 6 || $n == 7 ]] && ! grep -qw device-mapper /proc/devices; then
    t_record "I-LAB0$n" "NOT-EXECUTED" "lab0$n: kernel has no device-mapper (exit 2 prerequisite)"
  else
    check "I-LAB0$n" "lab0$n setup+verify+cleanup (rc=$rc)" test "$rc" -eq 0
  fi
  check "I-RES0$n" "no loop/mount/dir left after lab0$n" no_residue
done

# ---- NFR-02: two labs side by side, then cleanup, no residue
w1="$BASE/$(rid)"; w2="$BASE/$(rid)"
phase lab02 setup "$w1"; a=$?; phase lab09 setup "$w2"; b=$?
check I-NFR02-SETUP "lab02 and lab09 set up concurrently" test $((a + b)) -eq 0
l1="$(fact "$w1" loop)"; l2="$(fact "$w2" loop)"
check I-NFR02-DISTINCT "each run got its own loop ($l1, $l2)" test "$l1" != "$l2"
phase lab02 verify "$w1"; a=$?; phase lab09 verify "$w2"; b=$?
check I-NFR02-VERIFY "both verify while running side by side" test $((a + b)) -eq 0
phase lab02 cleanup "$w1"; a=$?; phase lab09 cleanup "$w2"; b=$?
check I-NFR02-CLEAN "both cleanups exit 0" test $((a + b)) -eq 0
check I-NFR02-RESIDUE "no residue after two labs" no_residue

# ---- TC-13: cleanup twice
w="$BASE/$(rid)"; phase lab03 setup "$w"
phase lab03 cleanup "$w"; a=$?; phase lab03 cleanup "$w"; b=$?
check I-TC13 "second cleanup is a no-op (rc $a then $b)" test "$a$b" == 00
check I-TC13-RES "no loops/mounts/dirs for the run" no_residue

# ---- TC-12: busy mount at cleanup -> no force, state kept
w="$BASE/$(rid)"; phase lab04 setup "$w"; m="$(fact "$w" mnt)"
( cd -- "$m" && exec sleep 600 ) & holder=$!
sleep 0.5
rc=0; phase lab04 cleanup "$w" || rc=$?
check I-TC12-RC "cleanup reports incomplete (exit 6)" test "$rc" -eq 6
check I-TC12-MOUNTED "mount left in place (no lazy/force)" bash -c "findmnt -rn --mountpoint '$m' -o TARGET >/dev/null"
check I-TC12-STATE "registry kept for documented intervention" test -f "$w/.state/registry.json"
check I-TC12-NOFORCE "no umount -l/-f in the run log" bash -c "! grep -qE 'MUTATE umount( [^ ]+)* (-l|-f|--lazy|--force)( |$)' -- '$w/logs/run.log'"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
rc=0; phase lab04 cleanup "$w" || rc=$?
check I-TC12-RETRY "cleanup succeeds after the holder exits" test "$rc" -eq 0
check I-TC12-RES "no residue" no_residue

# ---- TC-02: symlinked workdir and raw device are refused, nothing created
[[ -d "$BASE" ]] || mkdir -m 700 -- "$BASE"; real="$BASE/$(rid)"; mkdir -m 700 -- "$real"; link="$BASE/$(rid)"; ln -s -- "$real" "$link"
loops0="$(losetup -a | wc -l)"
rc=0; phase lab03 setup "$link" || rc=$?; check I-TC02-SYMLINK "symlinked workdir refused (rc 3)" test "$rc" -eq 3
rc=0; run "$R/labs/lab03/setup.sh" "${CONF[@]}" --workdir /dev/loop0 || rc=$?; check I-TC02-DEV "--workdir /dev/loop0 refused (rc 3)" test "$rc" -eq 3
rc=0; run "$R/labs/lab02/setup.sh" "${CONF[@]}" --device /dev/vda || rc=$?; check I-TC02-DEVICE "--device /dev/vda refused (rc 3)" test "$rc" -eq 3
check I-TC02-NOLOOP "no loop was attached" test "$(losetup -a | wc -l)" -eq "$loops0"
check I-TC02-EMPTY "real dir behind the symlink untouched" test -z "$(ls -A -- "$real")"
rm -- "$link"; rmdir -- "$real"

# ---- TC-03: registry loop backing not matching -> fail closed
w="$BASE/$(rid)"; phase lab03 setup "$w"; reg="$w/.state/registry.json"; cp -p -- "$reg" "$w/reg.orig"
jq '(.resources[] | select(.kind=="loop") | .backing_inode) |= . + 1' -- "$w/reg.orig" >"$w/reg.bad"; cat -- "$w/reg.bad" >"$reg"
rc=0; phase lab03 verify "$w" || rc=$?; check I-TC03-VERIFY "verify refuses forged backing inode (rc 3)" test "$rc" -eq 3
rc=0; phase lab03 cleanup "$w" || rc=$?; check I-TC03-CLEAN "cleanup refuses forged backing inode (rc 3)" test "$rc" -eq 3
check I-TC03-KEPT "loop still attached, nothing removed" bash -c "losetup -a | grep -qF -- '$w/'"
cat -- "$w/reg.orig" >"$reg"; rm -- "$w/reg.orig" "$w/reg.bad"
rc=0; phase lab03 cleanup "$w" || rc=$?; check I-TC03-RESTORE "cleanup works after registry restored" test "$rc" -eq 0
check I-TC03-RES "no residue" no_residue

# ---- TC-09 on real LVM metadata
rc=0; run "$R/tests/integration/lvm-foreign.sh" || rc=$?; check I-TC09 "foreign PV in lab VG blocks every LVM mutation and cleanup" test "$rc" -eq 0
check I-TC09-RES "no residue" no_residue

# ---- FR-14: dry-run of every lab changes nothing
loops0="$(losetup -a | wc -l)"
for n in 1 2 3 4 5 6 7 8 9; do run "$R/scripts/run-lab.sh" "lab0$n" --dry-run "${ALLOW[@]}"; done
check I-FR14 "dry-run of all labs: no loop, no mount, no dir" bash -c "[[ \$(losetup -a | wc -l) == $loops0 ]] && [[ -z \"\$(ls -A -- '$BASE' 2>/dev/null)\" ]]"

echo "log: $LOG"
t_summary
