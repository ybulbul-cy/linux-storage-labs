# LAB-01 — اكتشاف التخزين بالقراءة فقط

الفصل المرافق: [`guide/02-inspection.md`](../../guide/02-inspection.md)

## المتطلبات المسبقة
- VM تعليمية مع snapshot، `util-linux` و`coreutils`.
- لا يحتاج root: لا يغيّر أي block device.

## Precondition
- لا يوجد مجلد تشغيل؛ يُنشأ مجلد جديد `0700` تحت `/var/tmp/storage-lab/<run_id>`.

## Postcondition
- بعد cleanup: المجلد محذوف، ولا loops ولا mounts جديدة.

## الخطوات اليدوية
1. `findmnt -T "$WORKDIR" -o SOURCE,TARGET,FSTYPE,OPTIONS` — من أي جهاز وأي mount يأتي المجلد.
2. `df -B1 --output=source,target,size,used,avail "$WORKDIR"` — نفس المصدر والهدف بأرقام دقيقة.
3. `stat -f -c '%b %S' "$WORKDIR"` — `f_blocks` و`f_frsize`؛ حاصل ضربهما يساوي حجم `df`.
4. `lsblk -o NAME,TYPE,SIZE <source>` — الجهاز خلف الـ mount.
5. `truncate -s 64M obs/sparse.bin` ثم `du -B1 obs/sparse.bin` و`du -B1 --apparent-size obs/sparse.bin`.
6. اكتب 4 MiB عشوائية في `dense.bin` وقارن.
7. أنشئ 200 ملف فارغ في `many/` ثم `du --inodes many` و`df -i "$WORKDIR"`.

## شرح الـ flags
| الأمر | الخيار | المعنى |
|---|---|---|
| `findmnt` | `-T PATH` | الـ mount الذي يحتوي المسار |
| `df` | `-B1` | الوحدة بايت |
| `df` | `-i` | inodes بدل الكتل |
| `du` | `--apparent-size` | الحجم الظاهر لا المخصص |
| `du` | `--inodes` | عدّ الـ inodes |
| `stat` | `-f` | معلومات الـ filesystem (statfs) لا الملف |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab01 --dry-run
./scripts/run-lab.sh lab01 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| الفحص | المتوقع | الفعلي (2026-12-11، `docs/evidence/lab-reports/lab01-*`) |
|---|---|---|
| مصدر findmnt = مصدر df | متساويان | PASS (`/dev/vda`) |
| حجم df = f_blocks×f_frsize | متساويان | PASS |
| sparse.bin ظاهر | 67108864 B | PASS (67108864) |
| sparse.bin مخصص | < 1 MiB | PASS (0) |
| dense.bin مخصص | ≥ 4 MiB | PASS |
| inodes تحت many/ | 201 | PASS (201) |
| المجموع | 10 فحوص | **PASS 10/10** |

القيم مثل اسم الجهاز والأحجام الكلية تختلف بين الأنظمة؛ الـ verify يقارن العلاقات لا القيم الحرفية.

## Cleanup
`run-lab.sh` يشغّل `cleanup.sh` تلقائياً. يدوياً: `./scripts/run-lab.sh lab01 --confirm-disposable-vm --phase cleanup --workdir <dir>`.

## سؤال المراجعة
لماذا يعدّ `du --inodes many/` الرقم 201 وليس 200؟

## الإجابة
لأن المجلد `many` نفسه inode أيضاً، بالإضافة إلى 200 ملف.
