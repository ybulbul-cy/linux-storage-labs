#!/usr/bin/env bash
# LAB08 verify — restored names, hashes and metadata match the source
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab08
sl_parse_common_args "$@"
sl_lab_begin verify root acl
sl_verify_header
mnt="$(sl_fact_get mnt)"; d="$mnt/data"; bk="$(sl_fact_get backup)"; rdir="$(sl_fact_get restore)"
for p in "$bk" "$rdir" "$(sl_fact_get manifest)" "$(sl_fact_get meta)" "$(sl_fact_get acls)"; do sl_assert_in_workdir "$p"; done
meta() { ( cd -- "$1" && find . -xdev -printf '%P|%y|%m|%U|%G|%l|%n|%s\n' | LC_ALL=C sort ); }
acls() { ( cd -- "$1" && find . -xdev ! -type l -print0 | LC_ALL=C sort -z | xargs -0 getfacl -n -p -- ); }
sl_expect "backup archive unchanged since it was made (sha256)" "$(sl_fact_get backup_sha)" "$(sha256sum -- "$bk" | cut -d' ' -f1)"
man_saved="$(cat -- "$(sl_fact_get manifest)")"
sl_expect "source still matches the saved manifest" "$man_saved" "$(sl_manifest "$d")"
sl_expect "restored tree matches the saved manifest (names + sha256)" "$man_saved" "$(sl_manifest "$rdir")"
sl_report "   files in manifest: $(grep -c . <<<"$man_saved")"
sl_expect "restored metadata (type/mode/uid/gid/link target/link count/size) matches" "$(cat -- "$(sl_fact_get meta)")" "$(meta "$rdir")"
sl_expect "restored ACLs match" "$(cat -- "$(sl_fact_get acls)")" "$(acls "$rdir")"
sl_expect "symlink restored as a symlink to notes.txt" notes.txt "$(readlink -- "$rdir/link-to-notes")"
sl_expect "hard link restored (same inode as notes.txt)" "$(stat -c %i -- "$rdir/notes.txt")" "$(stat -c %i -- "$rdir/sub/hardlink-notes")"
sl_expect "owner of sub/owned.txt kept as numeric uid" "$(sl_fact_get owner_uid)" "$(stat -c %u -- "$rdir/sub/owned.txt")"
salloc="$(du -B1 -- "$rdir/sparse.img" | cut -f1)"
sl_expect_true "sparse file restored sparse (allocated < 1 MiB)" test "$salloc" -lt 1048576
diff_rc=0; tar --diff --file "$bk" -C "$d" >/dev/null 2>&1 || diff_rc=$?
sl_expect "tar --diff: archive vs live source shows no differences" 0 "$diff_rc"
sl_expect_true "restore lives on a different filesystem than the source (independent copy)" \
  test "$(stat -c %d -- "$rdir")" != "$(stat -c %d -- "$d")"
sl_verify_finish
