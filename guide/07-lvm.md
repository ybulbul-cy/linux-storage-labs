# 07 — LVM: PV وVG وLV (LAB-06)

> **حالة التنفيذ في هذا الإصدار:** LAB-06 وLAB-07 مكتوبان ومُختبران بالـ dry-run والـ mock، وجزء الـ metadata منهما (pvcreate/vgcreate/vgextend/vgreduce/pvremove) نُفّذ فعلياً في اختبار TC-09. لكن إنشاء LV لم يُنفَّذ في بيئة البناء لأن الـ kernel فيها بلا device-mapper (`dm_mod`). المخرجات أدناه **متوقعة** من توثيق LVM2، وليست نتائج تشغيل. راجع `docs/TEST_REPORT.md`.

## الهدف
أن تبني LVM معزولاً على image ثانية حجمها 1024 MiB: PV واحد، VG باسم عشوائي، LV بحجم 400 MiB عليه ext4، وتتأكد أن أوامر LVM ترى الـ PV الخاص بالمختبر فقط.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| PV (Physical Volume) | block device مهيأ لـ LVM (هنا loop كامل بلا partition). |
| VG (Volume Group) | مجمّع سعة من PV واحد أو أكثر. |
| LV (Logical Volume) | جهاز منطقي يُقتطع من الـ VG ويظهر كـ `/dev/<vg>/<lv>`. |
| PE / extent | وحدة التخصيص في الـ VG (افتراضياً 4 MiB). |
| device-mapper | طبقة الـ kernel التي تُنشئ أجهزة LV فعلياً (`/dev/dm-N`). |
| `--devices` | خيار LVM يحصر الأوامر في أجهزة محددة، فلا ترى PVs الأخرى في النظام. |
| LVM snapshot | LV يحفظ الكتل القديمة عند تغيّر الأصل (copy-on-write). |

## رسم الطبقات
```
 img-yyyyyy.img (1024 MiB)
   └─ /dev/loopM                         ← PV (كامل الجهاز)
        └─ VG gxxxxxx  (PE = 4 MiB, ~255 PE)
             └─ LV vxxxxx  400 MiB = 100 PE   → /dev/gxxxxxx/vxxxxx → /dev/dm-N
                  └─ ext4 (label fxxxxxx) → m-xxxxx/  [rw,nodev,nosuid,noexec]
             └─ free ≈ 155 PE  (مساحة للتوسيع في LAB-07)
```
### بديل نصي
ملف image ثانٍ يُربط بـ loop، والـ loop كاملاً يصبح PV. يُبنى عليه VG باسم عشوائي، تُقسم سعته إلى extents بحجم 4 MiB. منه يُنشأ LV بحجم 400 MiB (100 extent)، وعليه ext4 مركّب في مجلد المختبر. يبقى قرابة 155 extent حرة للتوسيع لاحقاً.

## المقدمات
- VM بـ kernel فيه device-mapper: `grep -w device-mapper /proc/devices` يجب أن يطبع سطراً. على Ubuntu: `sudo modprobe dm_mod` (انظر `docs/INSTALL.md`).
- `lvm2`. بدون udev تضبط المكتبة `DM_DISABLE_UDEV=1` تلقائياً.
- preflight يرفض LAB-06/07 (exit 2) إن غاب device-mapper.

## الأوامر
كل أمر LVM يمرّ بـ `--devices <loop>` حتى لا يرى أي قرص آخر:
```bash
pvcreate -q --devices /dev/loopM -- /dev/loopM
vgcreate -q --devices /dev/loopM -- gxxxxxx /dev/loopM
lvcreate -q -y --devices /dev/loopM -L 400M -n vxxxxx -- gxxxxxx
mkfs.ext4 -q -L fxxxxxx -U <uuid> -- /dev/gxxxxxx/vxxxxx
pvs --devices /dev/loopM --reportformat json -o pv_name,vg_name,vg_uuid
vgs --devices /dev/loopM -o vg_name,pv_count,lv_count,vg_extent_size,vg_free_count
lvs --devices /dev/loopM -o lv_name,lv_size --units b --nosuffix
```
- `-q -y`: هادئ، وأجب نعم عن الأسئلة (لأننا تحققنا مسبقاً بأنفسنا).
- `-L 400M`: الحجم بالـ MiB (LVM يستخدم وحدات ثنائية لـ M الكبيرة).
- `--units b --nosuffix`: الأحجام بالبايت، أرقاماً فقط، للمقارنة الدقيقة.

## المخرجات المتوقعة
(متوقعة، غير منفّذة في بيئة البناء)
```
  VG      #PV #LV  Ext   Free PE
  gxxxxxx   1   1  4.00m     ~155
  LV      LSize
  vxxxxx  419430400
```

## لماذا ومتى
- LVM يتيح توسيع volume دون إعادة تقسيم القرص، ونقل البيانات بين أقراص (`pvmove`)، وsnapshots.
- **LVM snapshot ليس backup مستقلاً:** يعيش في نفس الـ VG وعلى نفس الأقراص. إن تلف القرص أو حُذف الـ VG ضاع الأصل والـ snapshot معاً، وإن امتلأت مساحة الـ COW يصبح الـ snapshot غير صالح. الـ backup الحقيقي نسخة على وسيط آخر (LAB-08).

## المخاطر
- `vgcreate`/`lvcreate` بدون `--devices` قد يرى PVs حقيقية في النظام. لذلك المكتبة تحصر كل أمر بالـ loop المسجل.
- VG يحوي PV غير مسجّل (أضافه شخص آخر): المكتبة ترفض أي تعديل وأي cleanup (TC-09، نُفّذ فعلياً على الـ metadata).

## التحقق
`labs/lab06/verify.sh`: PV واحد هو الـ loop المسجل وينتمي للـ VG، `pv_count=1` و`lv_count=1`، حجم الـ LV 400 MiB بالضبط، `sl_check_vg` ينجح، الـ mount مصدره الـ LV وهدفه داخل المجلد، UUID من blkid يطابق، وsha256 لملف العينة ثابت.

## Cleanup
عكسي: `umount` ← `lvremove` ← `vgremove` ← `pvremove` ← `losetup --detach` ← حذف الـ image. كل خطوة تتحقق من الـ registry ومن أن الـ VG لا يحوي إلا PV مسجلاً.

## سؤال المراجعة
لماذا يستخدم المختبر اسم VG عشوائياً مثل `gk3m7qz` بدل `vg0` أو `data`؟

## الإجابة
لسببين: أسماء مثل `vg0` أو `ubuntu-vg` قد تكون موجودة فعلاً على النظام فيحدث تصادم أو تعديل لـ VG حقيقي؛ والأسماء المتوقعة أسهل في التخمين والاستهداف. الاسم العشوائي المسجل في الـ registry يضمن أن الـ cleanup لا يلمس إلا VG المختبر.

## المراجع
- `man 8 lvm`, `man 8 pvcreate`, `man 8 vgcreate`, `man 8 lvcreate`, `man 7 lvmsystemid` — https://man7.org/linux/man-pages/
- LVM2 — https://sourceware.org/lvm2/
