# 02 — الاكتشاف بالقراءة فقط (LAB-01)

## الهدف
أن تقرأ حالة التخزين دون تغيير: من أي جهاز يأتي هذا المجلد، كم حجمه وكم استُخدم منه، ولماذا يختلف `df` عن `du`، وما هو الـ inode.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| `df` | يسأل الـ filesystem (عبر `statfs`) عن الكتل الكلية والحرة. |
| `du` | يمشي على الملفات ويجمع الكتل المخصّصة لكل منها. |
| inode | سجل metadata لكل ملف: المالك، الصلاحيات، الأحجام، مؤشرات الكتل. لا يحوي الاسم. |
| free inodes | عدد الملفات الإضافية الممكن إنشاؤها؛ ينفد أحياناً قبل نفاد المساحة. |
| apparent size | الحجم الذي يراه البرنامج (`ls -l`). |
| allocated size | الكتل المحجوزة فعلاً على القرص (`du`). |
| sparse file | ملف فيه "ثقوب" لم تُكتب، فحجمه الظاهر أكبر من المخصّص. |

## رسم الطبقات
```
 df ──► statfs(filesystem) ──► f_blocks, f_bfree, f_files, f_ffree
 du ──► stat(file) لكل ملف ──► st_blocks × 512
 findmnt ──► /proc/self/mountinfo ──► SOURCE, TARGET, FSTYPE, OPTIONS
 lsblk ──► /sys/block ──► NAME, TYPE, SIZE
```
### بديل نصي
`df` يسأل الـ filesystem مرة واحدة عن أرقامه الكلية. `du` يمر على كل ملف ويجمع كتله. `findmnt` يقرأ جدول الـ mounts من `/proc`. `lsblk` يقرأ الأجهزة من `/sys`.

## المقدمات
- لا صلاحيات root مطلوبة. LAB-01 يعمل كمستخدم عادي في المجلد.

## الأوامر
```bash
findmnt -T "$WORKDIR" -o SOURCE,TARGET,FSTYPE,OPTIONS
df -B1 --output=source,target,size,used,avail "$WORKDIR"
df -i "$WORKDIR"                      # -i = inodes بدل الكتل
truncate -s 64M sparse.bin            # ملف sparse: لا يكتب بيانات
du -B1 sparse.bin                     # المخصص فعلاً
du -B1 --apparent-size sparse.bin     # الحجم الظاهر
du --inodes many/                     # عدد الـ inodes تحت المجلد
```
- `-B1`: الوحدة بايت واحد، تجنباً للتقريب.
- `--output=`: يحدد أعمدة `df`.
- `--apparent-size`: يجعل `du` يعرض الحجم الظاهر بدل الكتل.

## المخرجات المتوقعة
من التشغيل الفعلي في `docs/evidence/lab-reports/lab01-*.report.txt`:
```
sparse.bin: apparent=67108864 bytes, allocated=0 bytes
many/: inodes=201, allocated=4096 bytes (only the directory blocks)
```
200 ملف فارغ تستهلك 201 inode (200 ملف + المجلد) لكنها لا تستهلك كتل بيانات تقريباً.

## لماذا ومتى
- إذا قال `df` إن القرص ممتلئ و`du` لا يجد الملفات: احتمال ملف محذوف ما زال مفتوحاً، أو ملفات تحت mount point مخفية، أو مساحة محجوزة لـ root.
- إذا فشل إنشاء ملف مع وجود مساحة: افحص `df -i`؛ ربما نفدت الـ inodes (يُعرض في LAB-09).

## المخاطر
هذا الفصل قراءة فقط. الخطر الوحيد سوء التفسير، مثل حذف ملف sparse ظناً أنه يستهلك 64 MiB.

## التحقق
LAB-01 يتحقق آلياً أن `findmnt` و`df` يذكران نفس المصدر والهدف، وأن حجم `df` يساوي `f_blocks × f_frsize` من `stat -f`.

## Cleanup
`./scripts/run-lab.sh lab01 ...` يحذف المجلد `obs-xxxx` المسجل فقط.

## سؤال المراجعة
ملف حجمه في `ls -l` يساوي 64 MiB، و`du` يقول 0. هل يمكن حذف الملف لتحرير 64 MiB؟

## الإجابة
لا. الملف sparse؛ كتله غير مخصّصة، فحذفه لا يحرر مساحة تُذكر. الرقم الذي يهم المساحة هو `du` (allocated)، لا `ls -l` (apparent).

## المراجع
- `man 1 df`, `man 1 du`, `man 2 statfs`, `man 7 inode` — https://man7.org/linux/man-pages/
