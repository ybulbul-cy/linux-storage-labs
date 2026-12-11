# 10 — التشخيص وحل المشاكل (LAB-09)

## الهدف
أن تشخّص أربع مشاكل شائعة داخل sandbox، وتحدد السبب، وتعيد الحالة: قرص ممتلئ، نفاد الـ inodes، رفض صلاحيات، وUUID خاطئ في fstab. ثم fsck للقراءة فقط على filesystem غير مركّب.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| ENOSPC | "No space left on device": لا كتل أو لا inodes. |
| EACCES | "Permission denied": صلاحية ناقصة في الملف أو في أحد المجلدات على المسار. |
| `namei -l` | يعرض صلاحيات كل مكوّن في المسار، فيظهر أين ينقطع الوصول. |
| `e2fsck -n` | فحص بالقراءة فقط: يجيب "no" على كل سؤال إصلاح. |
| reserved blocks | نسبة كتل محجوزة لـ root (`-m`)؛ المختبر يجعلها 0 ليظهر الامتلاء بوضوح. |

## رسم الطبقات
```
 S1 ENOSPC  : df -h (100%) → du -x -d1 (أكبر مجلد) → find -printf '%b %p' (أكبر ملف) → حذف الملف المسجل
 S2 inodes  : df -h (مساحة موجودة) لكن df -i (IUse 100%) → السبب عدد الملفات لا حجمها
 S3 EACCES  : namei -l path → "drwx------ <uid> <gid> locked" → chgrp + chmod 0750
 S5 fsck    : e2fsck على mounted → رفض (exit 3) ; umount → e2fsck -n -f → rc 0
 S4 UUID    : findmnt --verify (fstab نسخة بـ UUID خاطئ) → خطأ → رفض mount → تصحيح → تحقق → mount
```
### بديل نصي
السيناريو الأول: القرص ممتلئ، فنبحث من الأعلى إلى الأسفل: `df` ثم أكبر مجلد بـ `du` ثم أكبر ملف بـ `find`. الثاني: مساحة موجودة لكن الـ inodes نفدت، يظهر ذلك في `df -i`. الثالث: رفض وصول، و`namei -l` يكشف المجلد المغلق. الخامس: fsck يُرفض على filesystem مركّب، وبعد الفصل يعمل بالقراءة فقط. الرابع: نسخة fstab بـ UUID خاطئ يكشفها `findmnt --verify`، فيُرفض التركيب حتى تُصحّح.

## المقدمات
- root داخل الـ VM. المختبر يبني filesystem صغيراً (128 MiB، `-N 1024 -m 0`).

## الأوامر
```bash
df -h "$M"; df -i "$M"
du -x -B1 -d1 "$M" | sort -n | tail -3       # -x: لا تعبر إلى filesystems أخرى
find "$M/<top>" -xdev -type f -printf '%b\t%p\n' | sort -n | tail -1   # %b = كتل 512 B
namei -l "$M/locked/file"
e2fsck -n -f -- /dev/loopNp1                 # فقط بعد umount
findmnt --verify --tab-file "$WORKDIR/fstab-bad"
```
- `-d1`: عمق واحد فقط. `%b`: عدد الكتل المخصصة.
- `-f` مع `e2fsck`: افحص حتى لو بدا الـ filesystem سليماً. `-n`: لا تعدّل شيئاً.

## المخرجات المتوقعة
من `docs/evidence/lab-reports/lab09-*.report.txt` (نتيجة فعلية: 26/26)، مقتطفات:
```
-- S1 full disk
PASS  kernel said ENOSPC
PASS  du -x -d1 pointed at the scenario dir as the largest
PASS  largest file inside it is the blob
-- S2 inode exhaustion
PASS  df -i IUse% reached 100 (= 100)
PASS  while blocks were still free (Use% < 50)
-- S3 permission denied
PASS  error was EACCES
PASS  namei showed the 0700 directory as the cause
-- S4 wrong UUID
PASS  findmnt --verify flagged the wrong-UUID copy
PASS  lab refused to mount from the wrong-UUID copy (safety exit 3) (= 3)
-- S5 fsck
PASS  fsck refused while mounted (safety exit 3) (= 3)
PASS  e2fsck -n -f on the unmounted fs: exit 0 (= 0)
RESULT: PASS (26/26)
```

## لماذا ومتى
- ابدأ من الأعلى (`df`) ثم انزل؛ لا تبدأ بالحذف.
- إذا `df -h` فيه مساحة والكتابة تفشل، افحص `df -i` فوراً.
- **لا تشغّل fsck إصلاحياً على filesystem مركّب:** الـ kernel يعدّل نفس الـ metadata في الوقت نفسه، والنتيجة تلف. حتى الإصلاح على غير المركّب قرار يدوي بعد backup؛ لهذا المشروع لا يشغّل إلا `-n`.

## المخاطر
- `rm` لملف مفتوح لا يحرر المساحة حتى تُغلقه العملية (`lsof +L1` يكشفها).
- `chmod 777` كحل سريع لـ EACCES يفتح البيانات للجميع؛ الحل الصحيح أقل صلاحية تكفي (هنا group + `0750`).

## التحقق
`labs/lab09/verify.sh` يتحقق من كل سيناريو: السبب المشخَّص، الاستعادة (الملف الكبير حُذف والمساحة عادت، الوصول نجح بعد الإصلاح)، رفض fsck المركّب، نجاح `-n` على غير المركّب، ورفض الـ UUID الخاطئ ثم نجاح النسخة المصححة.

## Cleanup
كالمعتاد: umount ← loop ← image. لا fsck إصلاحي في أي مرحلة.

## سؤال المراجعة
مستخدم لا يستطيع فتح `/srv/a/b/c/report.txt` رغم أن صلاحية الملف `0644`. ما أول أمر تستخدمه ولماذا؟

## الإجابة
`namei -l /srv/a/b/c/report.txt`. صلاحية الملف وحدها لا تكفي؛ يحتاج المستخدم صلاحية `x` (search) على كل مجلد في المسار. `namei -l` يعرض mode ومالك كل مكوّن، فيظهر أي مجلد يقطع الوصول.

## المراجع
- `man 8 e2fsck`, `man 1 namei`, `man 1 du`, `man 1 find`, `man 3 errno` — https://man7.org/linux/man-pages/
