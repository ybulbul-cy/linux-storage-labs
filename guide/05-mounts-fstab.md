# 05 — الـ mount وملف fstab التجريبي (LAB-04)

## الهدف
أن تركّب filesystem على مجلد lab بخيارات آمنة، وتجرّب `ro`/`rw`، وتكتب نسخة fstab خاصة بالمختبر وتتحقق منها دون لمس `/etc/fstab` ودون `mount -a`.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| mount point | مجلد يصبح جذر الـ filesystem المركّب. |
| `ro` / `rw` | قراءة فقط / قراءة وكتابة. |
| `nodev` | لا تعامل ملفات الأجهزة على هذا الـ filesystem كأجهزة. |
| `nosuid` | تجاهل بتات setuid/setgid للبرامج. |
| `noexec` | منع تنفيذ البرامج منه مباشرة. |
| `noatime` | لا تكتب وقت الوصول عند كل قراءة. |
| remount | تغيير الخيارات دون فصل الـ filesystem. |
| fstab | جدول ستة حقول: source target type options dump pass. |
| `findmnt --verify` | يفحص جدول fstab نحوياً ومنطقياً دون أي mount. |

## رسم الطبقات
```
 fixtures/fstab.lab (قالب، لا يُنسخ إلى /etc)
        │  sl_render_fstab: يبدّل @FS_UUID@ و@MOUNT_TARGET@
        ▼
 <workdir>/fstab-xxxx  (نسخة داخل المجلد)
        │  findmnt --verify --tab-file <copy>        (فحص فقط)
        │  mount --fstab <copy> --target <m-xxxxx>   (هدف واحد صريح)
        ▼
 UUID=… → /dev/loopNp1 → m-xxxxx  [ro,nodev,nosuid,noexec,noatime]
 /etc/fstab  ← لا يُقرأ للكتابة أبداً؛ يُحسب sha256 قبل وبعد
```
### بديل نصي
القالب في `fixtures/fstab.lab` فيه علامتان تُستبدلان بالـ UUID ومسار الـ mount. تُكتب النسخة داخل مجلد التشغيل، ثم تُفحص بـ `findmnt --verify`، ثم يُركّب منها هدف واحد فقط بـ `mount --fstab ... --target`. ملف `/etc/fstab` لا يتغير، ويُثبت ذلك بمقارنة sha256 قبل المختبر وبعده.

## المقدمات
- LAB-03 مفهوم (السكربت يبني partition وext4 بنفسه). صلاحيات root.

## الأوامر
```bash
mount -t ext4 -o rw,nodev,nosuid,noexec -- /dev/loopNp1 "$WORKDIR/m-xxxxx"
findmnt -J -o SOURCE,TARGET,FSTYPE,OPTIONS --mountpoint "$WORKDIR/m-xxxxx"
mount -o remount,ro,nodev,nosuid,noexec -- "$WORKDIR/m-xxxxx"
: > "$WORKDIR/m-xxxxx/probe"        # يفشل: Read-only file system (EROFS)
umount -- "$WORKDIR/m-xxxxx"
findmnt --verify --tab-file "$WORKDIR/fstab-xxxx"
mount --fstab "$WORKDIR/fstab-xxxx" --target "$WORKDIR/m-xxxxx"
```
- `--mountpoint PATH`: ابحث عن mount هدفه هذا المسار بالضبط (لا مطابقة جزئية).
- `--fstab FILE --target DIR`: استخدم جدولاً بديلاً وركّب هذا الهدف وحده. هذا بديل آمن لـ `mount -a`.

مثال النسخة المولّدة:
```
UUID=8fd4fba3-...   /var/tmp/storage-lab/<run_id>/m-xxxxx   ext4   ro,nodev,nosuid,noexec,noatime   0   0
```
الحقل الخامس `0` (dump قديم)، والسادس `0` يعني لا fsck عند الإقلاع.

## المخرجات المتوقعة
من `docs/evidence/lab-reports/lab04-*.report.txt`:
```
   options: ro,nosuid,nodev,noexec,noatime
   recorded ro error during setup: ... ro-probe: Read-only file system
   findmnt --verify --tab-file: rc=0 Success, no errors or warnings detected
PASS  /etc/fstab unchanged (sha256)
```

## لماذا ومتى
- `nodev,nosuid,noexec` مناسبة لأي filesystem لا تثق بمحتواه (USB، image من مصدر خارجي).
- `ro` للفحص الجنائي أو لمنع تعديل عرضي.
- `mount -a` يركّب كل ما في `/etc/fstab`؛ في مختبر قد يركّب أشياء غير مقصودة، لذلك ممنوع هنا (فحص ثابت في unit tests).

## المخاطر
- خطأ في `/etc/fstab` الحقيقي قد يمنع الإقلاع. لهذا نعمل على نسخة فقط.
- UUID خاطئ في fstab: `findmnt --verify` يكشفه، والمكتبة ترفض التركيب منه (LAB-09).

## التحقق
`labs/lab04/verify.sh` (15 فحصاً): المصدر والهدف والنوع، وجود كل خيار من النسخة، رفض الكتابة حالياً، بقاء البيانات بعد remount/umount/mount (sha256)، نجاح `--verify`، وعدم تغيّر `/etc/fstab` وعدم ظهور الـ UUID فيه.

## Cleanup
`umount` عادي (بدون `-l` أو `-f`) بعد التأكد أن المصدر هو القسم المسجل والهدف داخل المجلد، ثم بقية السلسلة.

## سؤال المراجعة
لماذا يكتب LAB-04 الحقل السادس (pass) بقيمة `0` في نسخة fstab؟

## الإجابة
الحقل السادس يحدد ترتيب `fsck` عند الإقلاع. القيمة `0` تعني عدم الفحص. ملف image تعليمي لا يجب أن يفحصه النظام تلقائياً، ولا يجب أن يتوقف الإقلاع إن لم يجد الـ UUID.

## المراجع
- `man 5 fstab`, `man 8 mount`, `man 8 findmnt` — https://man7.org/linux/man-pages/
