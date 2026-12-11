#!/usr/bin/env bash
# docs-check.sh — FR-18 / NFR-06: every guide chapter and lab README has the
# required sections, relative links resolve, and LVM labs are not claimed as run.
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=lib.sh
source "$ROOT/tests/lib.sh"

need_guide=("## الهدف" "## المصطلحات" "## رسم الطبقات" "### بديل نصي" "## المقدمات" "## الأوامر"
  "## المخرجات المتوقعة" "## لماذا ومتى" "## المخاطر" "## التحقق" "## Cleanup" "## سؤال المراجعة"
  "## الإجابة" "## المراجع")
need_lab=("## المتطلبات المسبقة" "## Precondition" "## Postcondition" "## الخطوات اليدوية" "## شرح الـ flags"
  "## التشغيل الآلي" "## المخرجات المتوقعة مقابل الفعلية" "## Cleanup" "## سؤال المراجعة" "## الإجابة")
chapters=(00-safety 01-storage-model 02-inspection 03-partitions 04-filesystems 05-mounts-fstab
  06-permissions 07-lvm 08-capacity 09-backup-restore 10-troubleshooting)

has_all() {  # file, headings...
  local f="$1" h miss=(); shift
  for h in "$@"; do grep -qxF -- "$h" "$f" || miss+=("$h"); done
  ((${#miss[@]} == 0)) || { printf '  missing in %s: %s\n' "${f#"$ROOT"/}" "${miss[*]}" >&2; return 1; }
}

for c in "${chapters[@]}"; do
  f="$ROOT/guide/$c.md"
  if [[ -f "$f" ]] && has_all "$f" "${need_guide[@]}"; then t_record "D-GUIDE-$c" PASS "chapter has all required sections"
  else t_record "D-GUIDE-$c" FAIL "chapter missing or incomplete"; fi
  # the answer section must not be empty
  if awk '/^## الإجابة$/{a=1;next} /^## /{a=0} a && NF{n++} END{exit !(n>0)}' "$f" 2>/dev/null; then
    t_record "D-ANS-$c" PASS "review answer is present"
  else t_record "D-ANS-$c" FAIL "review answer empty"; fi
done

for n in 01 02 03 04 05 06 07 08 09; do
  f="$ROOT/labs/lab$n/README.md"
  if [[ -f "$f" ]] && has_all "$f" "${need_lab[@]}"; then t_record "D-LAB$n" PASS "lab README has all required sections"
  else t_record "D-LAB$n" FAIL "lab README missing or incomplete"; fi
done

# LVM labs must say NOT EXECUTED while this build has no device-mapper evidence.
for n in 06 07; do
  f="$ROOT/labs/lab$n/README.md"
  if grep -q 'NOT EXECUTED' "$f" && ! grep -qE '\*\*PASS [0-9]+/[0-9]+\*\*' "$f"; then
    t_record "D-HONEST-$n" PASS "lab$n README states NOT EXECUTED, claims no run result"
  else t_record "D-HONEST-$n" FAIL "lab$n README claims a result without evidence"; fi
done

# Relative markdown links resolve.
bad=0
while IFS= read -r -d '' f; do
  while IFS= read -r link; do
    [[ "$link" =~ ^(https?:|#|mailto:) ]] && continue
    target="$(dirname -- "$f")/${link%%#*}"
    [[ -e "$target" ]] || { printf '  broken link in %s: %s\n' "${f#"$ROOT"/}" "$link" >&2; bad=1; }
  done < <(grep -oE '\]\([^)]+\)' "$f" | sed -E 's/^\]\(//; s/\)$//')
done < <(find "$ROOT" -path "$ROOT/.git" -prune -o -path "$ROOT/logs" -prune -o -name '*.md' -print0)
if ((bad == 0)); then t_record D-LINKS PASS "all relative links resolve"; else t_record D-LINKS FAIL "broken relative links"; fi

t_summary
