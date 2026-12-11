# 09 — النسخ الاحتياطي والاستعادة (LAB-08)

## الهدف
أن تأخذ backup لملفات مختبر بـ `tar` مع الـ metadata (ملكية رقمية، صلاحيات، ACL، xattrs، روابط، ملفات sparse)، وتستعيده في مجلد منفصل، وتثبت التطابق بـ manifest من checksums.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| backup | نسخة مستقلة على وسيط أو مكان آخر، تبقى إن ضاع الأصل. |
| snapshot | صورة لحظية على نفس التخزين؛ ليست بديلاً عن backup (انظر الفصل 07). |
| manifest | قائمة `sha256  path` لكل ملف، تُحفظ مع الـ backup. |
| `--format=posix` | صيغة pax في tar؛ تحمل ACL وxattrs وأسماء طويلة. |
| `--numeric-owner` | يحفظ ويستعيد الـ UID/GID أرقاماً، لا أسماء قد تختلف بين الأنظمة. |
| `--sparse` | يحفظ الثقوب في الملفات الـ sparse بدل ملئها بأصفار. |
| `tar --diff` | يقارن الأرشيف مع الملفات على القرص. |

## رسم الطبقات
```
 src-xxxx/ (على ext4 داخل المختبر)
   random.bin (+ACL u:<uid>:r)  notes.txt  empty.txt
   sub/deep/nested.bin   sub/owned.txt (uid/gid عشوائي)
   link-to-notes → notes.txt (symlink)   sub/hardlink-notes = notes.txt (hardlink)
   sparse.img (8 MiB ظاهر، ~0 مخصّص)
        │ sha256 manifest + metadata + getfacl
        │ tar --create --format=posix --acls --xattrs --numeric-owner --sparse
        ▼
 backup-xxxx.tar  (+ sha256 للأرشيف)
        │ tar --extract --same-owner --same-permissions
        ▼
 restore-xxxx/  (مجلد مختلف، filesystem مختلف)  → مقارنة كل شيء
```
### بديل نصي
مجلد المصدر يحوي ملفات عادية وملفاً بمالك عشوائي وsymlink وhardlink وملفاً sparse وملفاً عليه ACL. تُحسب checksums والـ metadata والـ ACL، ثم يُنشأ أرشيف tar بصيغة posix مع كل الخيارات التي تحفظ الـ metadata. يُستخرج الأرشيف في مجلد مختلف على filesystem مختلف، ثم يُقارن كل شيء مع الأصل.

## المقدمات
- root (لاستعادة الملكية)، `tar` (GNU tar 1.35 مختبر)، `acl`.

## الأوامر
```bash
( cd src && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum ) > manifest.sha256
tar --create --file backup.tar --format=posix --acls --xattrs --numeric-owner --sparse -C src .
sha256sum backup.tar > backup.tar.sha256
tar --extract --file backup.tar --acls --xattrs --numeric-owner --same-owner --same-permissions -C restore
( cd restore && sha256sum -c ../manifest.sha256 )
tar --diff --file backup.tar -C src
getfacl -n -p -- restore/random.bin
```
- `LC_ALL=C sort -z`: ترتيب ثابت لا يتأثر باللغة؛ ضروري لمقارنة القوائم.
- `-C DIR`: انتقل إلى DIR قبل العملية فتُحفظ مسارات نسبية.
- `--same-owner --same-permissions`: استعد الملكية والصلاحيات كما في الأرشيف (يتطلب root).

## المخرجات المتوقعة
من `docs/evidence/lab-reports/lab08-*.report.txt` (نتيجة فعلية: 11/11):
```
PASS  restored tree matches the saved manifest (names + sha256)
PASS  restored ACLs match
PASS  hard link restored (same inode as notes.txt)
PASS  owner of sub/owned.txt kept as numeric uid
PASS  sparse file restored sparse (allocated < 1 MiB)
PASS  tar --diff: archive vs live source shows no differences (= 0)
PASS  restore lives on a different filesystem than the source (independent copy)
RESULT: PASS (11/11)
```

## لماذا ومتى
- قاعدة عملية: ثلاث نسخ، على وسيطين مختلفين، واحدة خارج الموقع (3-2-1).
- backup بلا اختبار استعادة لا يُعتمد عليه؛ لذلك المختبر يستعيد ويقارن.
- المقارنة بالـ hash لا بالحجم أو التاريخ، لأن ملفين بنفس الحجم قد يختلفان.

## المخاطر
- استعادة فوق الأصل قد تكتب فوق ملفات أحدث؛ استعد دائماً في مجلد منفصل ثم انقل.
- `tar` بدون `--numeric-owner` على نظام آخر قد يربط الملفات بمستخدم آخر يحمل نفس الاسم.
- بدون `--acls --xattrs` تضيع صلاحيات ACL بصمت.

## التحقق
`labs/lab08/verify.sh` (11 فحصاً): sha256 الأرشيف، المصدر والمستعاد مقابل الـ manifest، الـ metadata (`find -printf` مرتبة)، ACL، الـ symlink، الـ hardlink (inode واحد)، المالك الرقمي، الـ sparse، `tar --diff`، وأن المستعاد على filesystem مختلف.

## Cleanup
مجلدات `src`/`restore` والأرشيف مسجلة في الـ registry وتُحذف بعد التحقق من أنها داخل مجلد التشغيل.

## سؤال المراجعة
أخذت LVM snapshot لـ LV قبل ترقية، ثم تلف القرص الذي يحمل الـ VG. هل تستطيع الاستعادة من الـ snapshot؟

## الإجابة
لا. الـ snapshot موجود على نفس الـ VG ونفس القرص، ويعتمد على كتل الأصل غير المتغيرة. تلف القرص يُضيع الاثنين. الـ snapshot مفيد للرجوع السريع بعد خطأ منطقي، أما الحماية من تلف القرص فتحتاج backup على وسيط آخر.

## المراجع
- `man 1 tar` (GNU tar manual: https://www.gnu.org/software/tar/manual/), `man 1 sha256sum`, `man 1 getfacl` — https://man7.org/linux/man-pages/
