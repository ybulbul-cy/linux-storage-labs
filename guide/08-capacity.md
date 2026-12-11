# 08 — السعة والتوسيع (LAB-07)

> **حالة التنفيذ:** مثل LAB-06، هذا المختبر NOT EXECUTED في بيئة البناء لغياب device-mapper. رفض الـ shrink والتوسيع فوق المساحة الحرة مُختبر بالـ mock (unit tests). المخرجات أدناه متوقعة.

## الهدف
أن توسّع LV بمقدار 200 MiB ضمن الـ extents الحرة، ثم توسّع ext4 وهو مركّب (online)، وتراقب الحجم والـ inodes، وتثبت بـ checksums أن البيانات لم تتغير. ولا shrink.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| `lvextend -L +SIZE` | يزيد حجم الـ LV بمقدار SIZE. |
| `resize2fs` | يغيّر حجم ext4؛ بدون رقم يملأ حجم الجهاز. يدعم التكبير online. |
| online grow | التوسيع والـ filesystem مركّب ويُستخدم. |
| shrink | التصغير؛ يتطلب unmount وfsck، وأي خطأ في الترتيب يقطع البيانات. |
| free extents | `vg_free_count`؛ الحد الأعلى لأي توسيع. |

## رسم الطبقات
```
 قبل:  VG [■■■■■■■■■■ LV 100 PE ][□□□□□□□□□□□□□□□ free ~155 PE ]
 lvextend -L +200M
 بعد:  VG [■■■■■■■■■■■■■■■ LV 150 PE ][□□□□□□□□□□ free ~105 PE ]
 resize2fs /dev/g…/v…   → ext4 يكبر من ~400 MiB إلى ~600 MiB (inodes تزيد أيضاً)
```
### بديل نصي
قبل التوسيع يشغل الـ LV مئة extent ويبقى نحو 155 حراً. بعد `lvextend` بمقدار 200 MiB يصبح الـ LV 150 extent. ثم `resize2fs` يكبّر ext4 ليملأ الجهاز الجديد، فيزيد عدد الكتل والـ inodes.

## المقدمات
- LAB-06 يعمل في بيئتك (device-mapper موجود).

## الأوامر
```bash
vgs --devices /dev/loopM --reportformat json -o vg_name,vg_free --units b --nosuffix
lvextend -q --devices /dev/loopM -L +200M -- /dev/gxxxxxx/vxxxxx
resize2fs -- /dev/gxxxxxx/vxxxxx
df -B1 --output=size,itotal "$WORKDIR/m-xxxxx"
sha256sum -c manifest.sha256
```
- المكتبة تقبل فقط `+N` بالـ M داخل المساحة الحرة: `-100M` يُرفض (exit 3) وكذلك `+4096M` الأكبر من الحر.

## المخرجات المتوقعة
(متوقعة)
```
LV bytes: 419430400 → 629145600   (+209715200 = 200 MiB)
fs size and inode count: increased
sha256sum -c: all OK
```

## لماذا ومتى
- وسّع قبل أن يمتلئ الـ filesystem (راقب `df -h` و`df -i`).
- **لماذا لا shrink:** تصغير ext4 لا يتم online، ويجب تصغير الـ filesystem **قبل** الـ LV. عكس الترتيب يقطع نهاية الـ filesystem ويضيع البيانات. لهذا يرفض المشروع أي shrink.

## المخاطر
- `lvextend` بدون `resize2fs`: الجهاز أكبر لكن الـ filesystem لم يكبر؛ لا ضرر لكن لا فائدة.
- `lvreduce` قبل `resize2fs` أصغر: فقد بيانات. ممنوع هنا.

## التحقق
`labs/lab07/verify.sh`: زيادة الـ LV بـ 200 MiB بالضبط، زيادة حجم الـ fs والـ inodes، بقاؤه مركّباً `rw`، ثبات checksums، ورفض الـ shrink والتوسيع الزائد مسجّل.

## Cleanup
مثل LAB-06.

## سؤال المراجعة
VG فيه 50 extent حرة بحجم 4 MiB. هل ينجح `lvextend -L +250M`؟

## الإجابة
لا. الحر `50 × 4 = 200 MiB` فقط، والطلب 250 MiB. LVM يرفض، والمكتبة ترفض قبله (exit 3) لأنها تقارن الطلب بالبايت مع `vg_free` من `vgs --units b` (وهو عدد الـ extents الحرة مضروباً بحجم الـ extent).

## المراجع
- `man 8 lvextend`, `man 8 resize2fs`, `man 8 vgs` — https://man7.org/linux/man-pages/
- LVM2 — https://sourceware.org/lvm2/
