# LAB-06 — LVM معزول: PV/VG/LV وext4

الفصل المرافق: [`guide/07-lvm.md`](../../guide/07-lvm.md)

> **الحالة: NOT EXECUTED في بيئة البناء.** kernel بيئة البناء بلا device-mapper، فلا يمكن إنشاء LV. الـ dry-run ينجح، وحواجز LVM مختبرة بالـ mock، وTC-09 نُفّذ فعلياً على metadata الـ PV/VG. شغّله في VM فيها `dm_mod` (انظر `docs/INSTALL.md`).

## المتطلبات المسبقة
- root، `lvm2`، kernel فيه device-mapper: `grep -w device-mapper /proc/devices`.
- preflight يرفض هذا المختبر (exit 2) دون device-mapper.

## Precondition
- لا VG/LV باسم المختبر؛ الأسماء عشوائية لكل تشغيل (`g` + 6 أحرف، `v` + 5).

## Postcondition
- بعد cleanup: لا LV ولا VG ولا PV للمختبر، لا loop، لا image.

## الخطوات اليدوية
1. `truncate -s 1024M img-yyyyyy.img` ثم `losetup --find --show -- img-yyyyyy.img` (بلا partition؛ الـ loop كاملاً PV).
2. `pvcreate -q --devices /dev/loopM -- /dev/loopM`.
3. `vgcreate -q --devices /dev/loopM -- gxxxxxx /dev/loopM`.
4. `lvcreate -q -y --devices /dev/loopM -L 400M -n vxxxxx -- gxxxxxx`.
5. `mkfs.ext4 -q -L fxxxxxx -U <uuid> -- /dev/gxxxxxx/vxxxxx` ثم mount بـ `rw,nodev,nosuid,noexec`.
6. اكتب `sample.bin` (2 MiB) وسجّل sha256.
7. `pvs`/`vgs`/`lvs` مع `--devices /dev/loopM`.

## شرح الـ flags
| الأمر | الخيار | المعنى |
|---|---|---|
| كل أوامر LVM | `--devices DEV` | لا ترَ إلا هذا الجهاز |
| `lvcreate` | `-L 400M -n NAME` | الحجم والاسم |
| `-q -y` | | هادئ، ونعم تلقائياً بعد تحققنا |
| `lvs` | `--units b --nosuffix` | بايت، أرقام فقط |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab06 --dry-run
./scripts/run-lab.sh lab06 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| الفحص | المتوقع | الفعلي (2026-12-11) |
|---|---|---|
| PV واحد = الـ loop المسجل، في الـ VG | نعم | NOT EXECUTED |
| `pv_count=1`, `lv_count=1` | نعم | NOT EXECUTED |
| حجم الـ LV | 419430400 B | NOT EXECUTED |
| `sl_check_vg` | يمر | NOT EXECUTED |
| mount من الـ LV داخل المجلد | نعم | NOT EXECUTED |
| UUID وsha256 العينة | مطابقة | NOT EXECUTED |
| تشغيل حقيقي في بيئة البناء | — | exit 2: `missing prerequisite: device-mapper` |
| `--dry-run` | خطة بلا تغيير | PASS (I-FR14) |

## Cleanup
`umount` ← `lvremove` ← `vgremove` ← `pvremove` ← `losetup --detach` ← حذف الـ image؛ كل خطوة بعد التحقق أن الـ VG لا يحوي إلا PV مسجلاً.

## سؤال المراجعة
لماذا لا يُنشئ المختبر partition داخل الـ image الثانية قبل `pvcreate`؟

## الإجابة
LVM يقبل جهازاً كاملاً كـ PV. استخدام الـ loop كاملاً يقصر سلسلة الملكية (image → loop → PV) ويقلل الخطوات التي تحتاج تحققاً. على أقراص حقيقية يُفضَّل غالباً partition بنوع LVM لتوضيح الغرض لأدوات أخرى.
