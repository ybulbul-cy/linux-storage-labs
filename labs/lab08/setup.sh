#!/usr/bin/env bash
# LAB08 setup — backup lab files with tar, manifest checksums, restore into a separate directory
set -Eeuo pipefail
LAB_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# shellcheck source=../../scripts/common.sh
source "$LAB_ROOT/scripts/common.sh"
# shellcheck source=../../scripts/labkit.sh
source "$LAB_ROOT/scripts/labkit.sh"
trap 'sl_on_error $LINENO' ERR
SL_LAB=lab08
sl_parse_common_args "$@"
sl_lab_begin setup root acl
sl_build_mounted 512 rw,nodev,nosuid,noexec
mnt="$SL_B_MNT"
if [[ "$SL_DRY_RUN" == 1 ]]; then
  printf '[dry-run] would create a sample data set, a tar backup with ACLs/xattrs, a manifest, and a restore dir\n' >&2; exit 0
fi
d="$mnt/data"
install -d -m 0750 -- "$d" "$d/sub" "$d/sub/deep"
head -c 1048576 /dev/urandom >"$d/random.bin"
printf 'storage lab text %s\n' "$(sl_token 6)" >"$d/notes.txt"
: >"$d/empty.txt"
head -c 4096 /dev/urandom >"$d/sub/deep/nested.bin"
uo="$(sl_free_id uid)"; go="$(sl_free_id gid)"
install -m 0640 -o "$uo" -g "$go" /dev/null "$d/sub/owned.txt"; printf 'owned by a numeric id\n' >"$d/sub/owned.txt"
ln -s notes.txt "$d/link-to-notes"
ln "$d/notes.txt" "$d/sub/hardlink-notes"
truncate -s 8M -- "$d/sparse.img"
setfacl -m "u:$uo:r" -- "$d/random.bin"
sl_fact_set owner_uid "$uo"; sl_fact_set owner_gid "$go"

meta() { ( cd -- "$1" && find . -xdev -printf '%P|%y|%m|%U|%G|%l|%n|%s\n' | LC_ALL=C sort ); }
acls() { ( cd -- "$1" && find . -xdev ! -type l -print0 | LC_ALL=C sort -z | xargs -0 getfacl -n -p -- ); }
man_src="$SL_WORKDIR/manifest-$(sl_token 4).sha256"
( set -o noclobber; sl_manifest "$d" >"$man_src" ); chmod 600 -- "$man_src"; sl_register_file "$man_src"
meta_src="$SL_WORKDIR/meta-$(sl_token 4).txt"
( set -o noclobber; meta "$d" >"$meta_src" ); chmod 600 -- "$meta_src"; sl_register_file "$meta_src"
acl_src="$SL_WORKDIR/acl-$(sl_token 4).txt"
( set -o noclobber; acls "$d" >"$acl_src" ); chmod 600 -- "$acl_src"; sl_register_file "$acl_src"

bk="$SL_WORKDIR/backup-$(sl_token 4).tar"
sl_register_file "$bk"
tar --create --file "$bk" --format=posix --acls --xattrs --numeric-owner --sparse -C "$d" .
chmod 600 -- "$bk"
sl_fact_str backup "$bk"; sl_fact_str backup_sha "$(sha256sum -- "$bk" | cut -d' ' -f1)"
sl_fact_str manifest "$man_src"; sl_fact_str meta "$meta_src"; sl_fact_str acls "$acl_src"

rdir="$SL_WORKDIR/restore-$(sl_token 4)"
mkdir -m 0700 -- "$rdir"; sl_register_tree "$rdir"
tar --extract --file "$bk" --acls --xattrs --numeric-owner --same-owner --same-permissions -C "$rdir"
sl_fact_str restore "$rdir"
sl_info "LAB-08 setup done: backup=$bk restore=$rdir"
