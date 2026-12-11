# LAB-08 — backup وrestore مع manifest

الفصل المرافق: [`guide/09-backup-restore.md`](../../guide/09-backup-restore.md)

## المتطلبات المسبقة
- root، GNU tar (1.35 مختبر)، `acl`، `coreutils`.

## Precondition
- filesystem مختبر جديد (512 MiB) مركّب في المجلد.

## Postcondition
- بعد cleanup: الأرشيف والـ manifests ومجلد الاستعادة محذوفة، ولا loop.

## الخطوات اليدوية
1. أنشئ `data/`: `random.bin` (1 MiB)، `notes.txt`، `empty.txt`، `sub/deep/nested.bin`، `sub/owned.txt` (UID/GID عشوائي)، `link-to-notes` (symlink)، `sub/hardlink-notes` (hardlink)، `sparse.img` (8 MiB sparse)، وACL `u:<uid>:r` على `random.bin`.
2. احفظ manifest sha256، وmetadata (`find -printf '%P|%y|%m|%U|%G|%l|%n|%s'` مرتبة)، وACLs (`getfacl -n -p` مرتبة).
3. `tar --create --file backup.tar --format=posix --acls --xattrs --numeric-owner --sparse -C data .`
4. `tar --extract --file backup.tar --acls --xattrs --numeric-owner --same-owner --same-permissions -C restore-xxxx` (مجلد على filesystem آخر).
5. قارن كل شيء، و`tar --diff`.

## شرح الـ flags
| الخيار | المعنى |
|---|---|
| `--format=posix` | pax: يحمل ACL وxattrs |
| `--acls --xattrs` | احفظ واستعد ACL والسمات الموسعة |
| `--numeric-owner` | UID/GID أرقام |
| `--sparse` | احفظ الثقوب |
| `--same-owner --same-permissions` | استعد الملكية والصلاحية (root) |
| `--diff` | قارن الأرشيف بالقرص |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab08 --dry-run
./scripts/run-lab.sh lab08 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| الفحص | المتوقع | الفعلي (2026-12-11) |
|---|---|---|
| sha256 الأرشيف | ثابت منذ الإنشاء | PASS |
| المصدر والمستعاد مقابل الـ manifest | 7 ملفات مطابقة | PASS |
| metadata (نوع/mode/uid/gid/رابط/عدد روابط/حجم) | مطابقة | PASS |
| ACLs | مطابقة | PASS |
| symlink / hardlink | رابط إلى notes.txt / نفس الـ inode | PASS |
| مالك رقمي | محفوظ | PASS |
| sparse | < 1 MiB مخصص | PASS |
| `tar --diff` | rc 0 | PASS |
| filesystem مختلف | نعم | PASS |
| المجموع | 11 | **PASS 11/11** |

## Cleanup
حذف الملفات والمجلدات المسجلة فقط، ثم umount ← loop ← image.

## سؤال المراجعة
لماذا يرتّب المختبر مخرجات `find` و`getfacl` بـ `LC_ALL=C sort` قبل المقارنة؟

## الإجابة
لأن ترتيب المرور على الملفات يعتمد على ترتيب الـ directory entries داخل الـ filesystem، وقد يختلف بين الأصل والمستعاد مع أن المحتوى نفسه. الترتيب الثابت (بايت ببايت، بلا اعتماد على اللغة) يجعل المقارنة على المحتوى لا على الترتيب. هذا كان سبب FAIL حقيقي في نسخة أولى من المختبر وأُصلح.
