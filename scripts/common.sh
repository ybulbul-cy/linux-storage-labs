#!/usr/bin/env bash
# LAB NOTEBOOK — Linux Storage Labs: shared library.
#
# Sourced by every script. It never sources, evals or executes any state
# file. All storage mutations go through sl_mut (an allow-listed executor),
# all storage queries go through sl_q (an allow-listed read-only runner).
# Every mutation is preceded by ownership checks against the run registry.
#
# Exit codes (SRS §4):
#   0 success, 2 missing prerequisite / invalid args, 3 safety refusal,
#   4 command failure, 5 verification failure, 6 cleanup incomplete.

# shellcheck disable=SC2034  # constants are used by the scripts that source this file
if [[ -n "${_SL_COMMON_LOADED:-}" ]]; then return 0; fi
_SL_COMMON_LOADED=1

readonly SL_E_OK=0 SL_E_ARGS=2 SL_E_SAFETY=3 SL_E_CMD=4 SL_E_VERIFY=5 SL_E_CLEANUP=6
readonly SL_VERSION="1.0.0"
readonly SL_SCHEMA=1
readonly SL_MAX_IMAGES_MIB=2048      # NFR-03: images <= 2 GiB per run
readonly SL_MIN_FREE_BYTES=$((3 * 1024 * 1024 * 1024))   # NFR-03: >= 3 GiB free

SL_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly SL_ROOT
# Confirmation is only ever set by the --confirm-disposable-vm flag, never
# inherited from the environment. Dry-run may be inherited (it only adds safety).
SL_DRY_RUN="${SL_DRY_RUN:-0}"
[[ "$SL_DRY_RUN" == 1 ]] || SL_DRY_RUN=0
SL_CONFIRMED=0
SL_WORKDIR="${SL_WORKDIR:-}"
SL_RUN_ID="${SL_RUN_ID:-}"
SL_LAB="${SL_LAB:-}"
SL_LOG_FILE=""
SL_REPORT_FILE="${SL_REPORT_FILE:-}"
SL_CHECK_PASS=0
SL_CHECK_FAIL=0

umask 077
export LC_ALL=C

# ---------------------------------------------------------------- logging
sl_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

sl_log() {
  local level="$1"; shift
  local line
  line="[$(sl_now)] [${level}] $*"
  printf '%s\n' "$line" >&2
  if [[ -n "$SL_LOG_FILE" && "$SL_DRY_RUN" != 1 && -f "$SL_LOG_FILE" && ! -L "$SL_LOG_FILE" ]]; then
    printf '%s\n' "$line" >>"$SL_LOG_FILE" || true
  fi
}
sl_info() { sl_log INFO "$@"; }
sl_warn() { sl_log WARN "$@"; }

sl_die() {
  local code="$1"; shift
  local tag
  case "$code" in
    2) tag="INVALID/PREREQ" ;; 3) tag="SAFETY-REFUSAL" ;; 4) tag="COMMAND-FAILURE" ;;
    5) tag="VERIFY-FAILURE" ;; 6) tag="CLEANUP-INCOMPLETE" ;; *) tag="ERROR" ;;
  esac
  sl_log "$tag" "$*"
  exit "$code"
}

sl_quote() { local out="" a; for a in "$@"; do out+="$(printf '%q' "$a") "; done; printf '%s' "${out% }"; }

# ------------------------------------------------------------- test hooks
# A test executor/query hook is honoured only in test mode AND only when it
# is a regular file inside this repository's tests/mocks directory.
sl_is_test_mode() { [[ "${SL_TEST_MODE:-0}" == 1 ]]; }

# Resolves the hook into SL_HOOK_PATH in the CURRENT shell (never inside
# $(...)), so a refusal here really stops the caller instead of falling back
# to running the real command. Returns 1 only when no hook is set.
SL_HOOK_PATH=""
_sl_hook() {
  local var="$1" val canon
  SL_HOOK_PATH=""
  val="${!var:-}"
  [[ -z "$val" ]] && return 1
  sl_is_test_mode || sl_die "$SL_E_SAFETY" "$var is set outside test mode; refusing"
  canon="$(realpath -e -- "$val" 2>/dev/null)" || sl_die "$SL_E_SAFETY" "$var hook not found"
  [[ "$canon" == "$SL_ROOT/tests/mocks/"* && -f "$canon" && ! -L "$val" ]] \
    || sl_die "$SL_E_SAFETY" "$var hook must live in tests/mocks"
  SL_HOOK_PATH="$canon"
}

# ------------------------------------------------------------ executors
# Mutating commands. Anything not listed here can never be run by sl_mut.
readonly -a SL_MUTATORS=(truncate sgdisk losetup partprobe mkfs.ext4 tune2fs mount umount
  pvcreate vgcreate lvcreate lvextend lvremove vgremove pvremove vgchange resize2fs rm rmdir)
# Read-only commands for sl_q.
readonly -a SL_QUERIES=(losetup lsblk findmnt blkid pvs vgs lvs stat sgdisk df dumpe2fs e2fsck)

_sl_in_list() { local n="$1"; shift; local x; for x in "$@"; do [[ "$x" == "$n" ]] && return 0; done; return 1; }

sl_mut() {
  local cmd="$1"; shift
  _sl_in_list "$cmd" "${SL_MUTATORS[@]}" || sl_die "$SL_E_SAFETY" "mutator not allow-listed: $cmd"
  local a
  for a in "$@"; do
    case "$a" in
      -l|--lazy|-f|--force|-ff|--yes-really) [[ "$cmd" == umount ]] && sl_die "$SL_E_SAFETY" "umount force/lazy is never used" ;;
    esac
  done
  if [[ "$SL_DRY_RUN" == 1 ]]; then
    printf '[dry-run] would run: %s\n' "$(sl_quote "$cmd" "$@")" >&2
    return 0
  fi
  sl_info "MUTATE $(sl_quote "$cmd" "$@")"
  local rc=0
  if _sl_hook SL_EXEC; then
    "$SL_HOOK_PATH" "$cmd" "$@" || rc=$?
  else
    "$cmd" "$@" || rc=$?
  fi
  sl_info "MUTATE rc=$rc"
  return "$rc"
}

# Some query tools can also write (losetup -d, sgdisk --clear, e2fsck -y).
# For those, only the read-only argument shapes the labs use are accepted.
_sl_q_readonly_args() {
  local cmd="$1" a; shift
  case "$cmd" in
    e2fsck)
      [[ " $* " == *" -n "* ]] || sl_die "$SL_E_SAFETY" "e2fsck may only run with -n (read-only)"
      for a in "$@"; do
        case "$a" in -n|-f|--) ;; -*) sl_die "$SL_E_SAFETY" "e2fsck option not allowed in read-only mode: $a" ;; esac
      done ;;
    sgdisk)
      [[ "${1:-}" == -p || "${1:-}" == -i ]] || sl_die "$SL_E_SAFETY" "sgdisk query must start with -p or -i"
      local prev=""
      for a in "$@"; do
        case "$a" in
          -p|-i|--) ;;
          -*) sl_die "$SL_E_SAFETY" "sgdisk option not allowed in a query: $a" ;;
          *) [[ "$prev" != -i || "$a" =~ ^[0-9]{1,3}$ ]] || sl_die "$SL_E_SAFETY" "bad sgdisk -i value: $a" ;;
        esac
        prev="$a"
      done ;;
    losetup)
      [[ " $* " == *" --list "* ]] || sl_die "$SL_E_SAFETY" "losetup query must use --list"
      local prev=""
      for a in "$@"; do
        if [[ "$prev" == -O ]]; then [[ "$a" =~ ^[A-Z:,-]+$ ]] || sl_die "$SL_E_SAFETY" "bad losetup -O columns"; prev=""; continue; fi
        case "$a" in
          --json|--list|-O|--noheadings|--) ;;
          -*) sl_die "$SL_E_SAFETY" "losetup option not allowed in a query: $a" ;;
          *) [[ "$a" =~ ^/dev/loop[0-9]{1,4}$ ]] || sl_die "$SL_E_SAFETY" "losetup query target must be a loop device" ;;
        esac
        prev="$a"
      done ;;
  esac
}

sl_q() {
  local cmd="$1"; shift
  _sl_in_list "$cmd" "${SL_QUERIES[@]}" || sl_die "$SL_E_SAFETY" "query not allow-listed: $cmd"
  _sl_q_readonly_args "$cmd" "$@"
  if _sl_hook SL_QUERY; then
    "$SL_HOOK_PATH" "$cmd" "$@"
  else
    "$cmd" "$@"
  fi
}

# ------------------------------------------------------------ utilities
sl_need_cmd() {
  local c missing=()
  for c in "$@"; do command -v -- "$c" >/dev/null 2>&1 || missing+=("$c"); done
  ((${#missing[@]} == 0)) || sl_die "$SL_E_ARGS" "missing required tools: ${missing[*]}"
}

# Random lowercase base32 token ([a-z2-7]); nbytes of entropy.
sl_token() {
  local n="${1:-8}" t
  t="$(head -c "$n" /dev/urandom | base32 | tr -d '=\n' | tr '[:upper:]' '[:lower:]')"
  printf '%s' "$t"
}
sl_uuid() { cat /proc/sys/kernel/random/uuid; }

sl_require_root() {
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  [[ "$(id -u)" == 0 ]] || sl_die "$SL_E_ARGS" "this step needs root; run: sudo $0 ..."
}

sl_require_confirm() {
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  [[ "$SL_CONFIRMED" == 1 ]] || sl_die "$SL_E_SAFETY" \
    "refusing: pass --confirm-disposable-vm only inside a disposable VM with a fresh snapshot (this is an operator promise, not proof)"
}

# Refuse any symlink in any component of an absolute path.
sl_assert_no_symlink_components() {
  local p="$1" acc="" part
  [[ "$p" == /* ]] || sl_die "$SL_E_SAFETY" "path must be absolute: $p"
  local IFS=/
  for part in $p; do
    [[ -z "$part" ]] && continue
    [[ "$part" == "." || "$part" == ".." ]] && sl_die "$SL_E_SAFETY" "dot components not allowed: $p"
    acc+="/$part"
    if [[ -L "$acc" ]]; then sl_die "$SL_E_SAFETY" "symlink in path refused: $acc"; fi
  done
}

sl_canon() { realpath -m -- "$1"; }

# Path must be strictly inside the run workdir, canonical, symlink free.
sl_assert_in_workdir() {
  local p="$1" c
  [[ -n "$SL_WORKDIR" ]] || sl_die "$SL_E_SAFETY" "no workdir set"
  c="$(sl_canon "$p")"
  [[ "$c" == "$p" ]] || sl_die "$SL_E_SAFETY" "non-canonical path refused: $p"
  [[ "$c" == "$SL_WORKDIR/"* ]] || sl_die "$SL_E_SAFETY" "path outside workdir refused: $p"
  [[ "$c" != "/" ]] || sl_die "$SL_E_SAFETY" "target / refused"
  sl_assert_no_symlink_components "$c"
}

sl_base() {
  local b="${STORAGE_LAB_BASE:-/var/tmp/storage-lab}"
  b="$(sl_canon "$b")"
  case "$b" in
    /var/tmp/?*|/tmp/?*) ;;
    *) sl_die "$SL_E_SAFETY" "lab base must be under /var/tmp or /tmp: $b" ;;
  esac
  printf '%s' "$b"
}

sl_validate_base_dir() {
  local b="$1"
  sl_assert_no_symlink_components "$b"
  if [[ -e "$b" ]]; then
    [[ -d "$b" ]] || sl_die "$SL_E_SAFETY" "lab base is not a directory: $b"
    [[ "$(stat -c %u -- "$b")" == "$(id -u)" ]] || sl_die "$SL_E_SAFETY" "lab base not owned by caller: $b"
    local mode; mode="$(stat -c %a -- "$b")"
    [[ "$mode" == 700 ]] || sl_die "$SL_E_SAFETY" "lab base must be mode 700 (is $mode): $b"
  fi
}

sl_valid_run_id() { [[ "$1" =~ ^[a-z2-7]{12,32}$ ]]; }

# Resolve the workdir. mode=new creates nothing (registry init does).
sl_set_workdir() {
  local wd="$1" base
  base="$(sl_base)"
  sl_validate_base_dir "$base"
  if [[ -z "$wd" ]]; then
    SL_RUN_ID="$(sl_token 10)"
    wd="$base/$SL_RUN_ID"
  fi
  [[ "$wd" == /* ]] || sl_die "$SL_E_ARGS" "--workdir must be absolute"
  [[ "$wd" == /dev/* ]] && sl_die "$SL_E_SAFETY" "device paths are never accepted"
  sl_assert_no_symlink_components "$wd"
  local c; c="$(sl_canon "$wd")"
  [[ "$c" == "$wd" ]] || sl_die "$SL_E_SAFETY" "workdir must be canonical: $wd"
  [[ "$(dirname -- "$c")" == "$base" ]] || sl_die "$SL_E_SAFETY" "workdir must be $base/<run_id>: $wd"
  local id; id="$(basename -- "$c")"
  sl_valid_run_id "$id" || sl_die "$SL_E_ARGS" "workdir name must be a run id ([a-z2-7]{12,32}): $id"
  SL_WORKDIR="$c"; SL_RUN_ID="$id"
  export SL_WORKDIR SL_RUN_ID
}

# --------------------------------------------------------------- registry
sl_state_dir() { printf '%s/.state' "$SL_WORKDIR"; }
sl_reg_file() { printf '%s/.state/registry.json' "$SL_WORKDIR"; }

sl_reg_exists() { [[ -e "$(sl_reg_file)" || -L "$(sl_reg_file)" ]]; }

# jq program validating the registry. Fails closed on anything unexpected.
read -r -d '' SL_REG_SCHEMA <<'JQ' || true
def nat: type=="number" and . >= 0 and floor == .;
def under($w): type=="string" and startswith($w + "/") and (test("/\\.\\.?(/|$)")|not) and (test("//")|not);
def loopdev: type=="string" and test("^/dev/loop[0-9]{1,4}$");
def partdev: type=="string" and test("^/dev/loop[0-9]{1,4}p[0-9]{1,3}$");
def lvmname: type=="string" and test("^[a-z][a-z2-7]{7,30}$");
def lvpath: type=="string" and test("^/dev/[a-z][a-z2-7]{7,30}/[a-z][a-z2-7]{7,30}$");
def uuid36: type=="string" and test("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$");
def lvmuuid: type=="string" and test("^[A-Za-z0-9]{6}(-[A-Za-z0-9]{4}){5}-[A-Za-z0-9]{6}$");
def majmin: type=="string" and test("^[0-9]+:[0-9]+$");
def res($w):
  type=="object" and (.seq|nat) and
  ( if   .kind=="dir" or .kind=="tree" or .kind=="file" then (.path|under($w))
    elif .kind=="image" then (.path|under($w)) and (.inode|nat) and (.dev|majmin) and (.size_mib|nat)
    elif .kind=="loop" then (.device|loopdev) and (.backing|under($w)) and (.backing_inode|nat) and (.backing_dev|majmin)
    elif .kind=="partition" then (.device|partdev) and (.parent|loopdev) and (.number|nat) and (.parent as $pp | .device|startswith($pp + "p"))
    elif .kind=="filesystem" then ((.device|partdev) or (.device|lvpath)) and (.uuid|uuid36) and (.label|type=="string" and test("^[a-z][a-z2-7]{0,15}$"))
    elif .kind=="mount" then ((.source|partdev) or (.source|lvpath)) and (.target|under($w))
    elif .kind=="pv" then (.device|loopdev)
    elif .kind=="vg" then (.name|lvmname) and (.uuid|lvmuuid) and (.pvs|type=="array" and length>0 and all(.[]; loopdev))
    elif .kind=="lv" then (.vg|lvmname) and (.name|lvmname) and (.uuid|lvmuuid) and (.path|lvpath)
    else false end );
type=="object" and .schema==1 and (.run_id|type=="string" and test("^[a-z2-7]{12,32}$"))
and .run_id==$rid and .workdir==$w and .uid==$uid and (.lab|type=="string" and test("^lab0[1-9]$"))
and (.created|type=="string") and (.resources|type=="array" and all(.[]; res($w)))
and ([.resources[].seq]|length) == ([.resources[].seq]|unique|length)
and ((keys - ["schema","run_id","workdir","uid","lab","created","resources","tool"])|length==0)
JQ

# Validate state dir + registry file metadata and content. Fail closed.
sl_reg_validate() {
  local sd f uid
  sd="$(sl_state_dir)"; f="$(sl_reg_file)"; uid="$(id -u)"
  sl_assert_no_symlink_components "$SL_WORKDIR"
  [[ -d "$SL_WORKDIR" && ! -L "$SL_WORKDIR" ]] || sl_die "$SL_E_SAFETY" "workdir missing or not a directory"
  [[ "$(stat -c '%u %a' -- "$SL_WORKDIR")" == "$uid 700" ]] || sl_die "$SL_E_SAFETY" "workdir must be owned by caller with mode 700"
  [[ -d "$sd" && ! -L "$sd" ]] || sl_die "$SL_E_SAFETY" "state dir missing or symlink"
  [[ "$(stat -c '%u %a' -- "$sd")" == "$uid 700" ]] || sl_die "$SL_E_SAFETY" "state dir must be owned by caller with mode 700"
  [[ -f "$f" && ! -L "$f" ]] || sl_die "$SL_E_SAFETY" "registry missing, not regular, or symlink"
  [[ "$(stat -c '%u %a %h' -- "$f")" == "$uid 600 1" ]] || sl_die "$SL_E_SAFETY" "registry must be owned by caller, mode 600, single link"
  jq -e --arg w "$SL_WORKDIR" --arg rid "$SL_RUN_ID" --argjson uid "$uid" "$SL_REG_SCHEMA" "$f" >/dev/null 2>&1 \
    || sl_die "$SL_E_SAFETY" "registry failed validation (tampered or malformed): $f"
}

sl_reg_read() { sl_reg_validate; cat -- "$(sl_reg_file)"; }

_sl_reg_write() {  # stdin -> registry, atomically
  local f tmp
  f="$(sl_reg_file)"
  tmp="$(mktemp -- "$(sl_state_dir)/.reg.XXXXXXXX")"
  cat >"$tmp"
  chmod 600 -- "$tmp"
  jq -e --arg w "$SL_WORKDIR" --arg rid "$SL_RUN_ID" --argjson uid "$(id -u)" "$SL_REG_SCHEMA" "$tmp" >/dev/null 2>&1 \
    || { rm -f -- "$tmp"; sl_die "$SL_E_SAFETY" "refusing to write an invalid registry"; }
  mv -f -- "$tmp" "$f"
}

# Create workdir + state + empty registry for a new run.
sl_reg_init() {
  local lab="$1" base
  [[ "$SL_DRY_RUN" == 1 ]] && { printf '[dry-run] would create %s (mode 700) and registry\n' "$SL_WORKDIR" >&2; return 0; }
  base="$(dirname -- "$SL_WORKDIR")"
  if [[ ! -e "$base" ]]; then mkdir -m 700 -- "$base"; fi
  sl_validate_base_dir "$base"
  [[ -e "$SL_WORKDIR" || -L "$SL_WORKDIR" ]] && sl_die "$SL_E_SAFETY" "workdir already exists: $SL_WORKDIR"
  mkdir -m 700 -- "$SL_WORKDIR"
  mkdir -m 700 -- "$(sl_state_dir)"
  mkdir -m 700 -- "$SL_WORKDIR/logs"
  : >"$SL_WORKDIR/logs/run.log"; chmod 600 -- "$SL_WORKDIR/logs/run.log"
  SL_LOG_FILE="$SL_WORKDIR/logs/run.log"
  jq -n --arg rid "$SL_RUN_ID" --arg w "$SL_WORKDIR" --argjson uid "$(id -u)" --arg lab "$lab" \
     --arg ts "$(sl_now)" --arg tool "$SL_VERSION" \
     '{schema:1, run_id:$rid, workdir:$w, uid:$uid, lab:$lab, created:$ts, tool:$tool, resources:[]}' \
    | { f="$(sl_reg_file)"; tmp="$(mktemp -- "$(sl_state_dir)/.reg.XXXXXXXX")"; cat >"$tmp"; chmod 600 -- "$tmp"; mv -f -- "$tmp" "$f"; }
  sl_reg_validate
  sl_info "run $SL_RUN_ID initialised at $SL_WORKDIR"
}

# Attach to an existing run (validates). Sets log file.
sl_reg_open() {
  sl_reg_validate
  if [[ -f "$SL_WORKDIR/logs/run.log" && ! -L "$SL_WORKDIR/logs/run.log" ]]; then SL_LOG_FILE="$SL_WORKDIR/logs/run.log"; fi
  SL_REG_LAB="$(jq -r .lab -- "$(sl_reg_file)")"
}

# Add a resource object (JSON string); prints assigned seq.
sl_reg_add() {
  local obj="$1" cur
  [[ "$SL_DRY_RUN" == 1 ]] && { printf '0'; return 0; }
  cur="$(sl_reg_read)"
  local seq; seq="$(jq '[.resources[].seq] | (max // 0) + 1' <<<"$cur")"
  local new; new="$(jq --argjson o "$obj" --argjson s "$seq" '.resources += [($o + {seq:$s})]' <<<"$cur")" || sl_die "$SL_E_SAFETY" "bad resource object"
  _sl_reg_write <<<"$new"
  printf '%s' "$seq"
}

sl_reg_del() {
  local seq="$1" cur
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  cur="$(sl_reg_read)"
  local new; new="$(jq --argjson s "$seq" '.resources |= map(select(.seq != $s))' <<<"$cur")" || sl_die "$SL_E_SAFETY" "bad seq"
  _sl_reg_write <<<"$new"
}

sl_reg_update() {  # seq, jq-object-to-merge
  local seq="$1" patch="$2" cur
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  cur="$(sl_reg_read)"
  local new; new="$(jq --argjson s "$seq" --argjson p "$patch" '.resources |= map(if .seq==$s then . + $p else . end)' <<<"$cur")" || sl_die "$SL_E_SAFETY" "bad patch"
  _sl_reg_write <<<"$new"
}

# Print resources of a kind as compact JSON lines.
sl_reg_list() { sl_reg_read | jq -c --arg k "$1" '.resources[] | select(.kind==$k)'; }
sl_reg_get_seq() { sl_reg_read | jq -c --argjson s "$1" '.resources[] | select(.seq==$s)'; }

# -------------------------------------------------------- ownership checks
# Image file: regular, not symlink, inode/dev match registry.
sl_check_image() {
  local res="$1" path inode dev
  path="$(jq -r .path <<<"$res")"; inode="$(jq -r .inode <<<"$res")"; dev="$(jq -r .dev <<<"$res")"
  sl_assert_in_workdir "$path"
  [[ -f "$path" && ! -L "$path" ]] || sl_die "$SL_E_SAFETY" "image missing or not regular: $path"
  [[ "$(stat -c '%i %Hd:%Ld' -- "$path")" == "$inode $dev" ]] || sl_die "$SL_E_SAFETY" "image inode/device mismatch: $path"
}

# Loop: backing file path + inode + dev must match what we created.
sl_check_loop() {
  local res="$1" dev backing ino bdev info
  dev="$(jq -r .device <<<"$res")"; backing="$(jq -r .backing <<<"$res")"
  ino="$(jq -r .backing_inode <<<"$res")"; bdev="$(jq -r .backing_dev <<<"$res")"
  info="$(sl_q losetup --json --list -O NAME,BACK-FILE,BACK-INO,BACK-MAJ:MIN -- "$dev" 2>/dev/null)" \
    || sl_die "$SL_E_SAFETY" "cannot query loop $dev (fail closed)"
  jq -e --arg d "$dev" --arg b "$backing" --argjson i "$ino" --arg m "$bdev" \
    '[.loopdevices[]? | select(.name==$d and ."back-file"==$b and ."back-ino"==$i and ."back-maj:min"==$m)] | length==1' \
    <<<"$info" >/dev/null 2>&1 || sl_die "$SL_E_SAFETY" "loop $dev backing file does not match registry (fail closed)"
}

sl_loop_is_attached() {  # dev -> 0 if attached to registered backing
  local res="$1" dev info
  dev="$(jq -r .device <<<"$res")"
  info="$(sl_q losetup --json --list -O NAME,BACK-FILE,BACK-INO,BACK-MAJ:MIN 2>/dev/null)" || return 2
  jq -e --arg d "$dev" '[.loopdevices[]? | select(.name==$d)] | length==1' <<<"$info" >/dev/null 2>&1
}

sl_find_loop_res() { sl_reg_read | jq -c --arg d "$1" '.resources[] | select(.kind=="loop" and .device==$d)'; }

# Partition: registered, child of a registered+verified loop (lsblk -J).
sl_check_partition() {
  local res="$1" dev parent lres info
  dev="$(jq -r .device <<<"$res")"; parent="$(jq -r .parent <<<"$res")"
  lres="$(sl_find_loop_res "$parent")"
  [[ -n "$lres" ]] || sl_die "$SL_E_SAFETY" "partition parent $parent not registered"
  sl_check_loop "$lres"
  info="$(sl_q lsblk -J -o NAME,PATH,TYPE,PKNAME -- "$parent" 2>/dev/null)" || sl_die "$SL_E_SAFETY" "cannot query $parent"
  jq -e --arg p "$parent" --arg d "$dev" \
    '[.blockdevices[]? | select(.path==$p and .type=="loop") | .children[]? | select(.path==$d and .type=="part")] | length==1' \
    <<<"$info" >/dev/null 2>&1 || sl_die "$SL_E_SAFETY" "$dev is not a partition child of registered $parent"
}

# Every mountpoint of a device must be inside workdir; returns list on stdout.
sl_mounts_of() {
  local dev="$1" out
  out="$(sl_q findmnt -J -n -o SOURCE,TARGET --source "$dev" 2>/dev/null)" || { printf ''; return 0; }
  jq -r '.filesystems[]?.target' <<<"$out"
}
sl_check_not_mounted_outside() {
  local dev="$1" t
  while IFS= read -r t; do
    [[ -z "$t" ]] && continue
    [[ "$t" == "$SL_WORKDIR/"* ]] || sl_die "$SL_E_SAFETY" "$dev is mounted outside the lab at $t"
  done < <(sl_mounts_of "$dev")
}
sl_check_unmounted() {
  local dev="$1" m
  m="$(sl_mounts_of "$dev")"
  [[ -z "$m" ]] || sl_die "$SL_E_SAFETY" "$dev is mounted ($m); refusing"
}

# Block device for a filesystem/mount source: verify ownership chain.
sl_check_block_source() {
  local dev="$1" res
  if [[ "$dev" =~ ^/dev/loop[0-9]+p[0-9]+$ ]]; then
    res="$(sl_reg_read | jq -c --arg d "$dev" '.resources[] | select(.kind=="partition" and .device==$d)')"
    [[ -n "$res" ]] || sl_die "$SL_E_SAFETY" "$dev is not a registered partition"
    sl_check_partition "$res"
  elif [[ "$dev" =~ ^/dev/[a-z][a-z2-7]+/[a-z][a-z2-7]+$ ]]; then
    res="$(sl_reg_read | jq -c --arg d "$dev" '.resources[] | select(.kind=="lv" and .path==$d)')"
    [[ -n "$res" ]] || sl_die "$SL_E_SAFETY" "$dev is not a registered LV"
    sl_check_lv "$res"
  else
    sl_die "$SL_E_SAFETY" "unsupported block source refused: $dev"
  fi
  sl_check_not_mounted_outside "$dev"
}

# VG: only registered PVs (count from metadata + host-wide scan for the UUID).
sl_check_vg() {
  local res="$1" name uuid pvs_reg dargs=() p info n_meta
  name="$(jq -r .name <<<"$res")"; uuid="$(jq -r .uuid <<<"$res")"
  mapfile -t pvs_reg < <(jq -r '.pvs[]' <<<"$res")
  for p in "${pvs_reg[@]}"; do
    local pres; pres="$(sl_reg_read | jq -c --arg d "$p" '.resources[] | select(.kind=="pv" and .device==$d)')"
    [[ -n "$pres" ]] || sl_die "$SL_E_SAFETY" "VG $name lists unregistered PV $p"
    local lres; lres="$(sl_find_loop_res "$p")"; [[ -n "$lres" ]] || sl_die "$SL_E_SAFETY" "PV $p is not a registered loop"
    sl_check_loop "$lres"
    dargs+=(--devices "$p")
  done
  info="$(sl_q vgs "${dargs[@]}" --reportformat json -o vg_name,vg_uuid,pv_count --units b 2>/dev/null)" \
    || sl_die "$SL_E_SAFETY" "cannot query VG $name (fail closed)"
  n_meta="$(jq -r --arg n "$name" --arg u "$uuid" '[.report[0].vg[]? | select(.vg_name==$n and .vg_uuid==$u) | .pv_count] | .[0] // empty' <<<"$info")"
  [[ -n "$n_meta" ]] || sl_die "$SL_E_SAFETY" "VG $name/$uuid not found on registered PVs"
  [[ "$n_meta" == "${#pvs_reg[@]}" ]] || sl_die "$SL_E_SAFETY" "VG $name has $n_meta PVs in metadata but ${#pvs_reg[@]} registered (foreign PV)"
  # Host-wide read-only scan: no PV outside the registry may carry this VG UUID.
  info="$(sl_q pvs --reportformat json -o pv_name,vg_uuid 2>/dev/null)" || sl_die "$SL_E_SAFETY" "cannot scan PVs (fail closed)"
  local foreign
  foreign="$(jq -r --arg u "$uuid" '.report[0].pv[]? | select(.vg_uuid==$u) | .pv_name' <<<"$info" | while IFS= read -r p; do
      _sl_in_list "$p" "${pvs_reg[@]}" || printf '%s\n' "$p"; done)"
  [[ -z "$foreign" ]] || sl_die "$SL_E_SAFETY" "VG $name contains foreign PV(s): $foreign"
}

sl_find_vg_res() { sl_reg_read | jq -c --arg n "$1" '.resources[] | select(.kind=="vg" and .name==$n)'; }

sl_check_lv() {
  local res="$1" vg name uuid vres info dargs=()
  vg="$(jq -r .vg <<<"$res")"; name="$(jq -r .name <<<"$res")"; uuid="$(jq -r .uuid <<<"$res")"
  vres="$(sl_find_vg_res "$vg")"; [[ -n "$vres" ]] || sl_die "$SL_E_SAFETY" "LV $vg/$name: VG not registered"
  sl_check_vg "$vres"
  local p; while IFS= read -r p; do dargs+=(--devices "$p"); done < <(jq -r '.pvs[]' <<<"$vres")
  info="$(sl_q lvs "${dargs[@]}" --reportformat json -o lv_name,vg_name,lv_uuid 2>/dev/null)" || sl_die "$SL_E_SAFETY" "cannot query LV (fail closed)"
  jq -e --arg v "$vg" --arg n "$name" --arg u "$uuid" '[.report[0].lv[]? | select(.vg_name==$v and .lv_name==$n and .lv_uuid==$u)] | length==1' \
    <<<"$info" >/dev/null 2>&1 || sl_die "$SL_E_SAFETY" "LV $vg/$name uuid mismatch (fail closed)"
}

sl_vg_devargs() { local vres="$1" p; while IFS= read -r p; do printf -- '--devices\0%s\0' "$p"; done < <(jq -r '.pvs[]' <<<"$vres"); }

# --------------------------------------------------------- resource makers
sl_mkdir() {  # path inside workdir; registers kind=dir
  local p="$1"
  if [[ "$SL_DRY_RUN" == 1 ]]; then printf '[dry-run] would mkdir %s\n' "$p" >&2; return 0; fi
  sl_assert_in_workdir "$p"
  [[ -e "$p" ]] && sl_die "$SL_E_SAFETY" "already exists: $p"
  mkdir -m 700 -- "$p"
  sl_reg_add "$(jq -nc --arg p "$p" '{kind:"dir", path:$p}')" >/dev/null
}

sl_register_tree() {  # a directory tree we created and own (backups, restores)
  local p="$1"
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  sl_assert_in_workdir "$p"
  sl_reg_add "$(jq -nc --arg p "$p" '{kind:"tree", path:$p}')" >/dev/null
}
sl_register_file() {
  local p="$1"
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  sl_assert_in_workdir "$p"
  sl_reg_add "$(jq -nc --arg p "$p" '{kind:"file", path:$p}')" >/dev/null
}

sl_images_total_mib() { sl_reg_read | jq '[.resources[] | select(.kind=="image") | .size_mib] | add // 0'; }

# Create a sparse image file; prints its path.
sl_image_create() {
  local size_mib="$1" p
  [[ "$size_mib" =~ ^[0-9]+$ ]] || sl_die "$SL_E_ARGS" "bad image size"
  if [[ "$SL_DRY_RUN" == 1 ]]; then
    p="$SL_WORKDIR/img-<random>.img"
    sl_mut truncate -s "${size_mib}M" -- "$p"; printf '%s' "$p"; return 0
  fi
  local total; total="$(sl_images_total_mib)"
  (( total + size_mib <= SL_MAX_IMAGES_MIB )) || sl_die "$SL_E_SAFETY" "image budget exceeded (${total}+${size_mib} MiB > ${SL_MAX_IMAGES_MIB} MiB)"
  p="$SL_WORKDIR/img-$(sl_token 6).img"
  sl_assert_in_workdir "$p"
  [[ -e "$p" ]] && sl_die "$SL_E_SAFETY" "image exists: $p"
  ( set -o noclobber; : >"$p" ) || sl_die "$SL_E_CMD" "cannot create $p"
  chmod 600 -- "$p"
  local st; st="$(stat -c '%i %Hd:%Ld' -- "$p")"
  sl_reg_add "$(jq -nc --arg p "$p" --argjson i "${st% *}" --arg d "${st#* }" --argjson s "$size_mib" \
      '{kind:"image", path:$p, inode:$i, dev:$d, size_mib:$s}')" >/dev/null
  sl_mut truncate -s "${size_mib}M" -- "$p" || sl_die "$SL_E_CMD" "truncate failed"
  printf '%s' "$p"
}

sl_image_res() { sl_reg_read | jq -c --arg p "$1" '.resources[] | select(.kind=="image" and .path==$p)'; }

# Write a GPT with one Linux partition INTO THE IMAGE FILE (never a device).
sl_image_partition_gpt() {
  local img="$1" name="$2"
  if [[ "$SL_DRY_RUN" != 1 ]]; then
    local res; res="$(sl_image_res "$img")"; [[ -n "$res" ]] || sl_die "$SL_E_SAFETY" "image not registered: $img"
    sl_check_image "$res"
    local att; att="$(sl_q losetup --json --list -O NAME,BACK-FILE 2>/dev/null || true)"
    [[ -n "$att" ]] || att='{"loopdevices":[]}'
    if jq -e --arg b "$img" '[.loopdevices[]? | select(."back-file"==$b)] | length>0' <<<"$att" >/dev/null 2>&1; then
      sl_die "$SL_E_SAFETY" "image is attached to a loop; partition the file before attaching"
    fi
  fi
  sl_mut sgdisk --clear --new=1:1MiB:0 --typecode=1:8300 --change-name=1:"$name" -- "$img" >/dev/null \
    || sl_die "$SL_E_CMD" "sgdisk failed"
}

# Attach image to a free loop; prints the loop device.
sl_loop_attach() {
  local img="$1" res dev
  if [[ "$SL_DRY_RUN" == 1 ]]; then sl_mut losetup --find --show --partscan -- "$img"; printf '/dev/loop<N>'; return 0; fi
  res="$(sl_image_res "$img")"; [[ -n "$res" ]] || sl_die "$SL_E_SAFETY" "image not registered: $img"
  sl_check_image "$res"
  dev="$(sl_mut losetup --find --show --partscan -- "$img" | tail -n1)" || sl_die "$SL_E_CMD" "losetup attach failed"
  [[ "$dev" =~ ^/dev/loop[0-9]{1,4}$ ]] || sl_die "$SL_E_CMD" "unexpected loop device: $dev"
  local ino bdev
  ino="$(jq -r .inode <<<"$res")"; bdev="$(jq -r .dev <<<"$res")"
  local lres; lres="$(jq -nc --arg d "$dev" --arg b "$img" --argjson i "$ino" --arg m "$bdev" \
      '{kind:"loop", device:$d, backing:$b, backing_inode:$i, backing_dev:$m}')"
  sl_reg_add "$lres" >/dev/null
  sl_check_loop "$lres"
  printf '%s' "$dev"
}

# Ask the kernel to read the loop's partition table, wait for the child node.
sl_loop_partitions() {
  local dev="$1" want="$2" i
  if [[ "$SL_DRY_RUN" == 1 ]]; then sl_mut partprobe -s -- "$dev"; printf '%sp1' "$dev"; return 0; fi
  local lres; lres="$(sl_find_loop_res "$dev")"; [[ -n "$lres" ]] || sl_die "$SL_E_SAFETY" "loop not registered: $dev"
  sl_check_loop "$lres"
  local child="${dev}p${want}"
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if sl_q lsblk -J -o NAME,PATH,TYPE -- "$dev" 2>/dev/null | jq -e --arg c "$child" '[.. | objects | select(.path?==$c and .type?=="part")] | length==1' >/dev/null 2>&1; then
      break
    fi
    sl_mut partprobe -s -- "$dev" >/dev/null 2>&1 || true
    sleep 0.5
  done
  local pres; pres="$(jq -nc --arg d "$child" --arg p "$dev" --argjson n "$want" '{kind:"partition", device:$d, parent:$p, number:$n}')"
  sl_reg_add "$pres" >/dev/null
  sl_check_partition "$pres"
  [[ -b "$child" ]] || sl_die "$SL_E_CMD" "partition node $child not present"
  printf '%s' "$child"
}

# ext4 on a registered partition or LV. Extra mkfs args after "--".
sl_mkfs_ext4() {
  local dev="$1" label="$2"; shift 2
  local uuid; uuid="$(sl_uuid)"
  if [[ "$SL_DRY_RUN" != 1 ]]; then
    [[ "$label" =~ ^[a-z][a-z2-7]{0,15}$ ]] || sl_die "$SL_E_ARGS" "bad label"
    sl_check_block_source "$dev"
    sl_check_unmounted "$dev"
    local fsres; fsres="$(sl_reg_read | jq -c --arg d "$dev" '.resources[] | select(.kind=="filesystem" and .device==$d)')"
    [[ -z "$fsres" ]] || sl_die "$SL_E_SAFETY" "filesystem already registered on $dev"
    sl_reg_add "$(jq -nc --arg d "$dev" --arg u "$uuid" --arg l "$label" '{kind:"filesystem", device:$d, uuid:$u, label:$l}')" >/dev/null
  fi
  sl_mut mkfs.ext4 -q -L "$label" -U "$uuid" "$@" -- "$dev" || sl_die "$SL_E_CMD" "mkfs.ext4 failed"
  printf '%s' "$uuid"
}

sl_mount() {  # source target options
  local src="$1" tgt="$2" opts="$3"
  if [[ "$SL_DRY_RUN" != 1 ]]; then
    sl_assert_in_workdir "$tgt"
    [[ -d "$tgt" && ! -L "$tgt" ]] || sl_die "$SL_E_SAFETY" "mount target must be an existing lab dir"
    sl_check_block_source "$src"
    if sl_is_mountpoint "$tgt"; then sl_die "$SL_E_SAFETY" "target already a mountpoint: $tgt"; fi
  fi
  [[ "$opts" =~ ^[a-z0-9,=_]+$ ]] || sl_die "$SL_E_ARGS" "bad mount options"
  sl_mut mount -t ext4 -o "$opts" -- "$src" "$tgt" || sl_die "$SL_E_CMD" "mount failed"
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  local mres; mres="$(sl_reg_read | jq -c --arg t "$tgt" '.resources[] | select(.kind=="mount" and .target==$t)')"
  if [[ -z "$mres" ]]; then
    sl_reg_add "$(jq -nc --arg s "$src" --arg t "$tgt" '{kind:"mount", source:$s, target:$t}')" >/dev/null
  fi
  sl_check_mount_live "$src" "$tgt"
}

sl_is_mountpoint() { sl_q findmnt -n -o TARGET --mountpoint "$1" >/dev/null 2>&1; }

sl_check_mount_live() {
  local src="$1" tgt="$2" info s want got ok=0
  info="$(sl_q findmnt -J -o SOURCE,TARGET,FSTYPE,OPTIONS --mountpoint "$tgt" 2>/dev/null)" || sl_die "$SL_E_SAFETY" "$tgt not mounted"
  want="$(readlink -f -- "$src" 2>/dev/null || printf '%s' "$src")"
  while IFS= read -r s; do
    [[ -z "$s" ]] && continue
    got="$(readlink -f -- "$s" 2>/dev/null || printf '%s' "$s")"
    if [[ "$s" == "$src" || "$got" == "$want" ]]; then ok=1; fi
  done < <(jq -r '.filesystems[]?.source' <<<"$info")
  (( ok )) || sl_die "$SL_E_SAFETY" "mount at $tgt is not from $src"
}

sl_remount() {  # target options (ro|rw ...)
  local tgt="$1" opts="$2" mres
  if [[ "$SL_DRY_RUN" != 1 ]]; then
    mres="$(sl_reg_read | jq -c --arg t "$tgt" '.resources[] | select(.kind=="mount" and .target==$t)')"
    [[ -n "$mres" ]] || sl_die "$SL_E_SAFETY" "mount not registered: $tgt"
    sl_check_block_source "$(jq -r .source <<<"$mres")"
    sl_check_mount_live "$(jq -r .source <<<"$mres")" "$tgt"
  fi
  [[ "$opts" =~ ^[a-z0-9,=_]+$ ]] || sl_die "$SL_E_ARGS" "bad mount options"
  sl_mut mount -o "remount,$opts" -- "$tgt" || sl_die "$SL_E_CMD" "remount failed"
}

# Unmount a registered mount; never lazy/force. Returns 1 if busy.
sl_umount_res() {
  local res="$1" src tgt
  src="$(jq -r .source <<<"$res")"; tgt="$(jq -r .target <<<"$res")"
  sl_assert_in_workdir "$tgt"
  if [[ "$SL_DRY_RUN" != 1 ]] && ! sl_is_mountpoint "$tgt"; then
    sl_info "not mounted (already clean): $tgt"; return 0
  fi
  [[ "$SL_DRY_RUN" == 1 ]] || sl_check_mount_live "$src" "$tgt"
  if ! sl_mut umount -- "$tgt"; then
    sl_warn "umount failed (busy?) for $tgt — not forcing; state kept for documented intervention"
    return 1
  fi
}

sl_unmount_target() {
  local tgt="$1" res
  if [[ "$SL_DRY_RUN" == 1 ]]; then sl_mut umount -- "$tgt"; return 0; fi
  res="$(sl_reg_read | jq -c --arg t "$tgt" '.resources[] | select(.kind=="mount" and .target==$t)')"
  [[ -n "$res" ]] || sl_die "$SL_E_SAFETY" "mount not registered: $tgt"
  sl_umount_res "$res" || sl_die "$SL_E_CLEANUP" "unmount failed: $tgt"
  sl_reg_del "$(jq -r .seq <<<"$res")"
}

# fsck strictly read-only, strictly on an unmounted registered fs.
sl_fsck_readonly() {
  local dev="$1"
  [[ "$SL_DRY_RUN" == 1 ]] && { printf '[dry-run] would run: e2fsck -n -f %s\n' "$dev" >&2; return 0; }
  sl_check_block_source "$dev"
  sl_check_unmounted "$dev"
  sl_q e2fsck -n -f -- "$dev"
}

# ------------------------------------------------------------------- LVM
sl_pv_create() {
  local dev="$1"
  if [[ "$SL_DRY_RUN" != 1 ]]; then
    local lres; lres="$(sl_find_loop_res "$dev")"; [[ -n "$lres" ]] || sl_die "$SL_E_SAFETY" "PV target not a registered loop: $dev"
    sl_check_loop "$lres"; sl_check_unmounted "$dev"
    sl_reg_add "$(jq -nc --arg d "$dev" '{kind:"pv", device:$d}')" >/dev/null
  fi
  sl_mut pvcreate -q --devices "$dev" -- "$dev" || sl_die "$SL_E_CMD" "pvcreate failed"
}

sl_vg_create() {  # name pv...
  local name="$1"; shift
  local dargs=() p
  for p in "$@"; do
    dargs+=(--devices "$p")
    if [[ "$SL_DRY_RUN" != 1 ]]; then
      local pres; pres="$(sl_reg_read | jq -c --arg d "$p" '.resources[] | select(.kind=="pv" and .device==$d)')"
      [[ -n "$pres" ]] || sl_die "$SL_E_SAFETY" "PV not registered: $p"
      sl_check_loop "$(sl_find_loop_res "$p")"
    fi
  done
  sl_mut vgcreate -q "${dargs[@]}" -- "$name" "$@" || sl_die "$SL_E_CMD" "vgcreate failed"
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  local uuid; uuid="$(sl_q vgs "${dargs[@]}" --reportformat json -o vg_name,vg_uuid | jq -r --arg n "$name" '.report[0].vg[] | select(.vg_name==$n) | .vg_uuid')"
  local vres; vres="$(jq -nc --arg n "$name" --arg u "$uuid" --args '{kind:"vg", name:$n, uuid:$u, pvs:$ARGS.positional}' "$@")"
  sl_reg_add "$vres" >/dev/null
  sl_check_vg "$(sl_find_vg_res "$name")"
}

sl_lv_create() {  # vg name size
  local vg="$1" name="$2" size="$3" vres dargs=()
  if [[ "$SL_DRY_RUN" == 1 ]]; then sl_mut lvcreate -q -y -L "$size" -n "$name" -- "$vg"; return 0; fi
  vres="$(sl_find_vg_res "$vg")"; [[ -n "$vres" ]] || sl_die "$SL_E_SAFETY" "VG not registered: $vg"
  sl_check_vg "$vres"
  mapfile -d '' -t dargs < <(sl_vg_devargs "$vres")
  sl_mut lvcreate -q -y "${dargs[@]}" -L "$size" -n "$name" -- "$vg" || sl_die "$SL_E_CMD" "lvcreate failed"
  local uuid; uuid="$(sl_q lvs "${dargs[@]}" --reportformat json -o lv_name,vg_name,lv_uuid | jq -r --arg v "$vg" --arg n "$name" '.report[0].lv[] | select(.vg_name==$v and .lv_name==$n) | .lv_uuid')"
  sl_reg_add "$(jq -nc --arg v "$vg" --arg n "$name" --arg u "$uuid" --arg p "/dev/$vg/$name" '{kind:"lv", vg:$v, name:$n, uuid:$u, path:$p}')" >/dev/null
  sl_check_lv "$(sl_reg_read | jq -c --arg p "/dev/$vg/$name" '.resources[] | select(.kind=="lv" and .path==$p)')"
}

# Grow only (never shrink): size must be "+<n>M" and fit in free extents.
sl_lv_extend() {
  local path="$1" add="$2" res vres dargs=()
  [[ "$add" =~ ^\+([0-9]+)M$ ]] || sl_die "$SL_E_SAFETY" "only growth of the form +<n>M is allowed (no shrink)"
  local add_b=$(( BASH_REMATCH[1] * 1024 * 1024 ))
  if [[ "$SL_DRY_RUN" == 1 ]]; then sl_mut lvextend -q -L "$add" -- "$path"; return 0; fi
  res="$(sl_reg_read | jq -c --arg p "$path" '.resources[] | select(.kind=="lv" and .path==$p)')"
  [[ -n "$res" ]] || sl_die "$SL_E_SAFETY" "LV not registered: $path"
  sl_check_lv "$res"
  vres="$(sl_find_vg_res "$(jq -r .vg <<<"$res")")"
  mapfile -d '' -t dargs < <(sl_vg_devargs "$vres")
  local free; free="$(sl_q vgs "${dargs[@]}" --reportformat json --units b --nosuffix -o vg_name,vg_free | jq -r --arg n "$(jq -r .vg <<<"$res")" '.report[0].vg[] | select(.vg_name==$n) | .vg_free')"
  [[ "$free" =~ ^[0-9]+$ ]] || sl_die "$SL_E_SAFETY" "cannot read VG free space"
  (( add_b <= free )) || sl_die "$SL_E_SAFETY" "requested growth $add exceeds free extents ($free bytes)"
  sl_mut lvextend -q "${dargs[@]}" -L "$add" -- "$path" || sl_die "$SL_E_CMD" "lvextend failed"
}

sl_fs_grow_online() {  # LV path, mounted target
  local path="$1" tgt="$2"
  if [[ "$SL_DRY_RUN" != 1 ]]; then
    sl_check_block_source "$path"
    sl_check_mount_live "$path" "$tgt"
  fi
  sl_mut resize2fs -- "$path" || sl_die "$SL_E_CMD" "resize2fs failed"
}

# ---------------------------------------------------------------- cleanup
# Reverse order by seq. Only registered resources; each verified first.
# Returns via exit codes: 0 clean, 3 refusal, 6 incomplete.
sl_cleanup_all() {
  if ! sl_reg_exists; then
    if [[ -d "$SL_WORKDIR" ]]; then
      sl_die "$SL_E_SAFETY" "workdir exists without registry; refusing to touch it: $SL_WORKDIR"
    fi
    sl_info "nothing to clean for run $SL_RUN_ID (no registry, no workdir)"
    return 0
  fi
  sl_reg_open
  local list incomplete=0 res kind seq
  list="$(sl_reg_read | jq -c '.resources | sort_by(.seq) | reverse | .[]')"
  # Validate every resource first (fail closed before any mutation).
  while IFS= read -r res; do
    [[ -z "$res" ]] && continue
    kind="$(jq -r .kind <<<"$res")"
    case "$kind" in
      image) sl_check_image "$res" ;;
      loop) if sl_loop_is_attached "$res"; then sl_check_loop "$res"; fi ;;
      vg) sl_check_vg "$res" ;;
      lv) sl_check_lv "$res" ;;
      mount) sl_assert_in_workdir "$(jq -r .target <<<"$res")" ;;
      dir|tree|file) sl_assert_in_workdir "$(jq -r .path <<<"$res")" ;;
    esac
  done <<<"$list"
  while IFS= read -r res; do
    [[ -z "$res" ]] && continue
    kind="$(jq -r .kind <<<"$res")"; seq="$(jq -r .seq <<<"$res")"
    case "$kind" in
      mount)
        if sl_umount_res "$res"; then sl_reg_del "$seq"; else incomplete=1; break; fi ;;
      lv)
        local vres dargs=(); vres="$(sl_find_vg_res "$(jq -r .vg <<<"$res")")"
        mapfile -d '' -t dargs < <(sl_vg_devargs "$vres")
        if sl_mut lvremove -q -y "${dargs[@]}" -- "$(jq -r '.vg + "/" + .name' <<<"$res")"; then sl_reg_del "$seq"; else incomplete=1; break; fi ;;
      vg)
        local dargs=(); mapfile -d '' -t dargs < <(sl_vg_devargs "$res")
        if sl_mut vgremove -q -y "${dargs[@]}" -- "$(jq -r .name <<<"$res")"; then sl_reg_del "$seq"; else incomplete=1; break; fi ;;
      pv)
        local d; d="$(jq -r .device <<<"$res")"
        [[ "$SL_DRY_RUN" == 1 ]] || sl_check_loop "$(sl_find_loop_res "$d")"
        if sl_mut pvremove -q -y --devices "$d" -- "$d"; then sl_reg_del "$seq"; else incomplete=1; break; fi ;;
      filesystem|partition)
        sl_reg_del "$seq" ;;   # removed together with their loop/image
      loop)
        if [[ "$SL_DRY_RUN" == 1 ]] || sl_loop_is_attached "$res"; then
          [[ "$SL_DRY_RUN" == 1 ]] || sl_check_loop "$res"
          if sl_mut losetup --detach "$(jq -r .device <<<"$res")"; then sl_reg_del "$seq"; else incomplete=1; break; fi
        else
          sl_info "loop already detached: $(jq -r .device <<<"$res")"; sl_reg_del "$seq"
        fi ;;
      image)
        local p; p="$(jq -r .path <<<"$res")"
        [[ "$SL_DRY_RUN" == 1 ]] || sl_check_image "$res"
        if sl_mut rm -- "$p"; then sl_reg_del "$seq"; else incomplete=1; break; fi ;;
      file)
        local p; p="$(jq -r .path <<<"$res")"
        if [[ -e "$p" || -L "$p" ]]; then
          [[ -f "$p" && ! -L "$p" ]] || { sl_warn "not a regular file: $p"; incomplete=1; break; }
          sl_mut rm -- "$p" || { incomplete=1; break; }
        fi
        sl_reg_del "$seq" ;;
      tree)
        local p; p="$(jq -r .path <<<"$res")"
        if [[ -e "$p" ]]; then
          if [[ "$SL_DRY_RUN" != 1 ]] && sl_is_mountpoint "$p"; then sl_warn "tree is a mountpoint: $p"; incomplete=1; break; fi
          sl_mut rm -r --one-file-system --preserve-root=all -- "$p" || { incomplete=1; break; }
        fi
        sl_reg_del "$seq" ;;
      dir)
        local p; p="$(jq -r .path <<<"$res")"
        if [[ -e "$p" ]]; then
          if [[ "$SL_DRY_RUN" != 1 ]] && sl_is_mountpoint "$p"; then sl_warn "dir still a mountpoint: $p"; incomplete=1; break; fi
          sl_mut rmdir -- "$p" || { incomplete=1; break; }
        fi
        sl_reg_del "$seq" ;;
    esac
  done <<<"$list"
  if (( incomplete )); then
    sl_die "$SL_E_CLEANUP" "cleanup incomplete; state kept at $(sl_reg_file). Resolve the busy resource and re-run cleanup."
  fi
  [[ "$SL_DRY_RUN" == 1 ]] && return 0
  # Registry is now empty: remove our own bookkeeping, then the workdir.
  local left; left="$(sl_reg_read | jq '.resources | length')"
  [[ "$left" == 0 ]] || sl_die "$SL_E_CLEANUP" "registry not empty after cleanup"
  SL_LOG_FILE=""
  rm -f -- "$(sl_reg_file)"
  rmdir -- "$(sl_state_dir)"
  rm -f -- "$SL_WORKDIR/logs/run.log"
  rmdir -- "$SL_WORKDIR/logs" 2>/dev/null || true
  rmdir -- "$SL_WORKDIR" || sl_die "$SL_E_CLEANUP" "workdir not empty (unregistered content left untouched): $SL_WORKDIR"
  sl_info "cleanup complete for run $SL_RUN_ID"
}

# ------------------------------------------------------------ verify kit
sl_report() {
  printf '%s\n' "$*"
  if [[ -n "$SL_REPORT_FILE" && "$SL_DRY_RUN" != 1 ]]; then printf '%s\n' "$*" >>"$SL_REPORT_FILE"; fi
}
sl_pass() { SL_CHECK_PASS=$((SL_CHECK_PASS + 1)); sl_report "PASS  $*"; }
sl_fail() { SL_CHECK_FAIL=$((SL_CHECK_FAIL + 1)); sl_report "FAIL  $*"; }
sl_expect() {  # description expected actual
  if [[ "$2" == "$3" ]]; then sl_pass "$1 (= $3)"; else sl_fail "$1 (expected '$2', got '$3')"; fi
}
sl_expect_true() {  # description command...
  local d="$1"; shift
  if "$@" >/dev/null 2>&1; then sl_pass "$d"; else sl_fail "$d"; fi
}
sl_verify_header() {
  sl_report "== ${SL_LAB} verify — run ${SL_RUN_ID} — $(sl_now)"
  sl_report "   kernel: $(uname -r) | distro: $(. /etc/os-release && printf '%s' "$PRETTY_NAME")"
}
sl_verify_finish() {
  local total=$((SL_CHECK_PASS + SL_CHECK_FAIL))
  if (( SL_CHECK_FAIL == 0 && total > 0 )); then
    sl_report "RESULT: PASS (${SL_CHECK_PASS}/${total})"; return 0
  fi
  sl_report "RESULT: FAIL (${SL_CHECK_PASS}/${total} passed)"
  exit "$SL_E_VERIFY"
}

# Manifest: sha256 of every regular file under a dir, relative, sorted.
sl_manifest() {
  local dir="$1"
  ( cd -- "$dir" && find . -xdev -type f ! -name 'lost+found' -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum -- )
}

# ---------------------------------------------------------- arg parsing
sl_usage_common() {
  cat <<EOF
Options:
  --workdir DIR            run directory: $(sl_base 2>/dev/null || printf '/var/tmp/storage-lab')/<run_id>
  --confirm-disposable-vm  operator confirms a disposable VM with a fresh snapshot
  --dry-run                print planned actions; change nothing
  -h, --help
EOF
}

# Parses common flags. Any argument naming a device is a safety refusal.
sl_parse_common_args() {
  local wd=""
  while (($#)); do
    case "$1" in
      --workdir) (($# >= 2)) || sl_die "$SL_E_ARGS" "--workdir needs a value"; wd="$2"; shift 2 ;;
      --workdir=*) wd="${1#*=}"; shift ;;
      --confirm-disposable-vm) SL_CONFIRMED=1; shift ;;
      --dry-run) SL_DRY_RUN=1; shift ;;
      -h|--help) sl_usage_common; exit 0 ;;
      /dev/*|--device|--device=*|--disk|--disk=*) sl_die "$SL_E_SAFETY" "raw block devices are never accepted: $1" ;;
      *) sl_die "$SL_E_ARGS" "unknown argument: $1" ;;
    esac
  done
  [[ "$wd" == /dev/* ]] && sl_die "$SL_E_SAFETY" "raw block devices are never accepted: $wd"
  export SL_DRY_RUN
  SL_ARG_WORKDIR="$wd"
}

sl_on_error() {
  local rc=$? line="${1:-?}"
  # Safety refusals / verify / cleanup codes raised in subshells propagate as-is.
  # (A plain command failing with 2 is a command failure, so 2 maps to 4.)
  case "$rc" in 3|5|6) exit "$rc" ;; esac
  sl_log "COMMAND-FAILURE" "unexpected failure (rc=$rc) at line $line in $0; registered state kept for cleanup"
  exit "$SL_E_CMD"
}

# ------------------------------------------------------ fstab (lab copy)
# Render the teaching fstab template into a registered file inside the workdir.
sl_render_fstab() {  # uuid target -> prints path
  local uuid="$1" tgt="$2" out
  [[ "$uuid" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || sl_die "$SL_E_ARGS" "bad uuid"
  [[ "$tgt" =~ ^/[A-Za-z0-9/._-]+$ ]] || sl_die "$SL_E_ARGS" "bad target for fstab"
  out="$SL_WORKDIR/fstab-$(sl_token 4).lab"
  if [[ "$SL_DRY_RUN" == 1 ]]; then printf '[dry-run] would render %s from fixtures/fstab.lab\n' "$out" >&2; printf '%s' "$out"; return 0; fi
  sl_assert_in_workdir "$tgt"; sl_assert_in_workdir "$out"
  ( set -o noclobber; sed -e "s|@FS_UUID@|$uuid|" -e "s|@MOUNT_TARGET@|$tgt|" -- "$SL_ROOT/fixtures/fstab.lab" >"$out" )
  chmod 600 -- "$out"
  sl_register_file "$out"
  printf '%s' "$out"
}

# Mount exactly one explicit target from a lab fstab copy (never mount -a).
sl_mount_from_tab() {  # tabfile target
  local tab="$1" tgt="$2" entry src uuid dev fsres
  if [[ "$SL_DRY_RUN" == 1 ]]; then sl_mut mount --fstab "$tab" --target "$tgt"; return 0; fi
  sl_assert_in_workdir "$tab"; sl_assert_in_workdir "$tgt"
  [[ -f "$tab" && ! -L "$tab" ]] || sl_die "$SL_E_SAFETY" "fstab copy must be a regular lab file"
  [[ "$tab" != /etc/* ]] || sl_die "$SL_E_SAFETY" "the system fstab is never used"
  entry="$(sl_q findmnt --tab-file "$tab" -J -o SOURCE,TARGET,FSTYPE,OPTIONS 2>/dev/null)" || sl_die "$SL_E_SAFETY" "cannot parse $tab"
  [[ "$(jq '[.filesystems[]?] | length' <<<"$entry")" == 1 ]] || sl_die "$SL_E_SAFETY" "lab fstab must hold exactly one entry"
  src="$(jq -r '.filesystems[0].source' <<<"$entry")"
  [[ "$(jq -r '.filesystems[0].target' <<<"$entry")" == "$tgt" ]] || sl_die "$SL_E_SAFETY" "fstab target is not $tgt"
  [[ "$src" =~ ^UUID=([0-9a-f-]{36})$ ]] || sl_die "$SL_E_SAFETY" "lab fstab source must be UUID=..."
  uuid="${BASH_REMATCH[1]}"
  fsres="$(sl_reg_read | jq -c --arg u "$uuid" '.resources[] | select(.kind=="filesystem" and .uuid==$u)')"
  [[ -n "$fsres" ]] || sl_die "$SL_E_SAFETY" "UUID $uuid is not a registered lab filesystem"
  dev="$(jq -r .device <<<"$fsres")"
  # Duplicate UUIDs would make UUID= ambiguous: require exactly one device.
  local n; n="$(sl_q blkid -t "UUID=$uuid" -o device 2>/dev/null | grep -c . || true)"
  [[ "$n" == 1 ]] || sl_die "$SL_E_SAFETY" "UUID $uuid matches $n devices (must be exactly 1)"
  sl_check_block_source "$dev"
  sl_is_mountpoint "$tgt" && sl_die "$SL_E_SAFETY" "target already mounted: $tgt"
  sl_mut mount --fstab "$tab" --target "$tgt" || sl_die "$SL_E_CMD" "mount from lab fstab failed"
  local mres; mres="$(sl_reg_read | jq -c --arg t "$tgt" '.resources[] | select(.kind=="mount" and .target==$t)')"
  [[ -n "$mres" ]] || sl_reg_add "$(jq -nc --arg s "$dev" --arg t "$tgt" '{kind:"mount", source:$s, target:$t}')" >/dev/null
  sl_check_mount_live "$dev" "$tgt"
}
