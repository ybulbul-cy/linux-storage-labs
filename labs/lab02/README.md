# LAB-02 — image بحجم 512 MiB وGPT داخل loop

الفصل المرافق: [`guide/03-partitions.md`](../../guide/03-partitions.md)

## المتطلبات المسبقة
- root داخل VM مع snapshot؛ `gdisk` (sgdisk)، `util-linux`، `parted` (partprobe)، kernel فيه `loop`.

## Precondition
- لا loop مربوط بملفات المختبر؛ مجلد تشغيل جديد.

## Postcondition
- بعد cleanup: الـ loop مفصول، ملف الـ image محذوف، الـ registry فارغ ثم المجلد محذوف.

## الخطوات اليدوية
1. `truncate -s 512M img-xxxxxx.img` — ملف sparse بحجم 536870912 B.
2. `sgdisk --clear --new=1:1MiB:0 --typecode=1:8300 --change-name=1:pxxxxx -- img-xxxxxx.img` — الجدول يُكتب في الملف قبل أي ربط.
3. `losetup --find --show --partscan -- img-xxxxxx.img` — يطبع `/dev/loopN`.
4. `lsblk -J -o NAME,KNAME,PKNAME,PATH,TYPE -- /dev/loopN` — الابن `loopNp1` نوعه `part` وأبوه `loopN`.
5. `sgdisk -p -- img-xxxxxx.img` — الجدول مقروء من الملف.
6. `blkid -p -s PART_ENTRY_UUID -o value -- /dev/loopNp1` — يساوي GUID القسم في `sgdisk -i 1`.

## شرح الـ flags
| الأمر | الخيار | المعنى |
|---|---|---|
| `sgdisk` | `--clear` | جدول GPT جديد |
| `sgdisk` | `--new=1:1MiB:0` | قسم 1 من 1 MiB حتى النهاية |
| `sgdisk` | `--typecode=1:8300` | Linux filesystem |
| `losetup` | `--find --show` | أول loop حر، واطبع اسمه |
| `losetup` | `--partscan` | اقرأ جدول الأقسام |
| `lsblk` | `-J` | JSON |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab02 --dry-run
./scripts/run-lab.sh lab02 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| الفحص | المتوقع | الفعلي (2026-12-11) |
|---|---|---|
| backing الـ loop | path+inode+device مطابقة | PASS |
| حجم الملف | 536870912 B (لا 512000000) | PASS |
| عدد الأقسام / البداية / النوع | 1 / 2048 / 8300 | PASS |
| الابن في lsblk | `loopNp1`, `part`, أبوه `loopN` | PASS (`/dev/loop0p1`) |
| حجم القسم | (1048542−2048+1)×512 = 535805440 | PASS |
| PARTUUID | = GUID في الملف | PASS |
| المجموع | 12 | **PASS 12/12** |

## Cleanup
عكسي: سجل القسم ← `losetup --detach` بعد مطابقة backing ← حذف الملف بعد مطابقة inode/device.

## سؤال المراجعة
لماذا يُكتب جدول GPT في الملف قبل `losetup` وليس على `/dev/loopN`؟

## الإجابة
لأن الكتابة على ملف عادي لا يمكن أن تصيب قرصاً آخر حتى لو أخطأ رقم الـ loop. المكتبة ترفض تشغيل sgdisk إذا كان الملف مربوطاً بأي loop، ولا تمرر أي `/dev/*` إلى sgdisk.
