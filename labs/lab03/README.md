# LAB-03 — ext4 بـ LABEL وUUID

الفصل المرافق: [`guide/04-filesystems.md`](../../guide/04-filesystems.md)

## المتطلبات المسبقة
- كما في LAB-02، مع `e2fsprogs`.

## Precondition
- السكربت يبني image وloop وقسماً جديداً مسجلاً (لا يعتمد على تشغيل سابق).

## Postcondition
- بعد cleanup: لا loop، لا ملف image، لا مجلد.

## الخطوات اليدوية
1. ابنِ القسم كما في LAB-02.
2. `mkfs.ext4 -q -L fxxxxxx -U <uuid> -- /dev/loopNp1` — label وUUID عشوائيان يُسجلان في الـ registry قبل التنفيذ.
3. `blkid -p -o export -- /dev/loopNp1` — `TYPE=ext4` والـ label والـ UUID.
4. `dumpe2fs -h -- /dev/loopNp1` — block size وعدد الكتل والـ inodes والحالة `clean`.
5. `findmnt -rn -S /dev/loopNp1` — لا شيء (غير مركّب).

## شرح الـ flags
| الأمر | الخيار | المعنى |
|---|---|---|
| `mkfs.ext4` | `-L` | label (≤16 حرفاً) |
| `mkfs.ext4` | `-U` | UUID محدد مسبقاً |
| `blkid` | `-p` | قراءة مباشرة من الجهاز لا من cache |
| `dumpe2fs` | `-h` | رأس الـ superblock فقط |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab03 --dry-run
./scripts/run-lab.sh lab03 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| الفحص | المتوقع | الفعلي (2026-12-11) |
|---|---|---|
| TYPE | ext4 | PASS |
| LABEL / UUID | = registry | PASS |
| الحالة | clean | PASS |
| magic | 0xEF53 | PASS |
| inode count | > 0 | PASS (130816) |
| غير مركّب | نعم | PASS |
| المجموع | 8 | **PASS 8/8** |

## Cleanup
كما في LAB-02. لا `wipefs`.

## سؤال المراجعة
لماذا يولّد السكربت الـ UUID بنفسه ويمرره بـ `-U` بدل ترك `mkfs` يختاره؟

## الإجابة
ليُسجَّل في الـ registry قبل الكتابة، فيستطيع verify وcleanup لاحقاً التأكد أن الـ filesystem الموجود هو الذي أنشأه المختبر وليس شيئاً آخر على نفس الجهاز.
