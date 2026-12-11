# LAB-07 — توسيع LV وext4 online، دون shrink

الفصل المرافق: [`guide/08-capacity.md`](../../guide/08-capacity.md)

> **الحالة: NOT EXECUTED في بيئة البناء** (لا device-mapper). رفض الـ shrink والتوسيع الزائد مختبر بالـ mock (`u_lv_shrink_refused`, `u_lv_overfree_refused`).

## المتطلبات المسبقة
- كما في LAB-06.

## Precondition
- يبني LAB-06 كاملاً داخل تشغيله (LV 400 MiB مركّب).

## Postcondition
- بعد cleanup: لا شيء متبقٍ.

## الخطوات اليدوية
1. 5 ملفات بيانات (256 KiB إلى 1.25 MiB) في `data/` وmanifest sha256.
2. سجّل قبل: حجم الـ LV بالبايت، `df -B1 --output=size`، `df --output=itotal`.
3. جرّب `-100M` → مرفوض (exit 3). جرّب `+4096M` → مرفوض (أكبر من الحر).
4. `lvextend -q --devices /dev/loopM -L +200M -- /dev/gxxxxxx/vxxxxx`.
5. `resize2fs -- /dev/gxxxxxx/vxxxxx` (online).
6. سجّل بعد، ثم `sha256sum -c` على الـ manifest.

## شرح الـ flags
| الأمر | الخيار | المعنى |
|---|---|---|
| `lvextend` | `-L +200M` | زد 200 MiB (المكتبة تقبل `+<n>M` فقط) |
| `resize2fs` | بلا حجم | املأ الجهاز كاملاً |
| `df` | `--output=itotal` | إجمالي الـ inodes |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab07 --dry-run
./scripts/run-lab.sh lab07 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| الفحص | المتوقع | الفعلي (2026-12-11) |
|---|---|---|
| زيادة الـ LV | +209715200 B بالضبط | NOT EXECUTED |
| حجم الـ fs والـ inodes | أكبر من قبل | NOT EXECUTED |
| ما زال مركّباً rw | نعم | NOT EXECUTED |
| checksums | ثابتة | NOT EXECUTED |
| shrink `-100M` | مرفوض exit 3 | PASS بالـ mock (unit) |
| `+4096M` فوق الحر | مرفوض exit 3 | PASS بالـ mock (unit) |
| تشغيل حقيقي | — | exit 2: device-mapper غير موجود |
| `--dry-run` | خطة بلا تغيير | PASS (I-FR14) |

## Cleanup
مثل LAB-06.

## سؤال المراجعة
لماذا يجب تشغيل `resize2fs` بعد `lvextend` وليس قبله؟

## الإجابة
`resize2fs` يكبّر الـ filesystem إلى حجم الجهاز الحالي. قبل `lvextend` لا توجد مساحة إضافية، فلن يتغير شيء. ترتيب التكبير: الجهاز أولاً ثم الـ filesystem (والتصغير بالعكس، وهو ممنوع هنا).
