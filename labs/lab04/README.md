# LAB-04 — mount/unmount وro/rw ونسخة fstab

الفصل المرافق: [`guide/05-mounts-fstab.md`](../../guide/05-mounts-fstab.md)

## المتطلبات المسبقة
- root، `util-linux` بإصدار يدعم `findmnt --verify` و`mount --fstab` (2.39.3 مختبر).

## Precondition
- يُحسب sha256 لـ `/etc/fstab` في البداية (أو `absent`).

## Postcondition
- `/etc/fstab` بنفس الـ sha256، ولا mount باقٍ للمختبر، ولا loop.

## الخطوات اليدوية
1. ابنِ ext4 مسجلاً وركّبه: `mount -t ext4 -o rw,nodev,nosuid,noexec -- /dev/loopNp1 m-xxxxx`.
2. اكتب `note.bin` (64 KiB) واحسب sha256.
3. `mount -o remount,ro,nodev,nosuid,noexec -- m-xxxxx` ثم جرّب الكتابة: `Read-only file system`.
4. أعد `rw` ثم `umount -- m-xxxxx`.
5. ولّد نسخة fstab من `fixtures/fstab.lab` داخل المجلد، ثم `findmnt --verify --tab-file <copy>`.
6. `mount --fstab <copy> --target m-xxxxx` — هدف واحد صريح، لا `mount -a`.
7. `findmnt -J -o SOURCE,TARGET,FSTYPE,OPTIONS --mountpoint m-xxxxx`.

## شرح الـ flags
| الأمر | الخيار | المعنى |
|---|---|---|
| `mount` | `-o remount,ro` | غيّر الخيارات دون فصل |
| `mount` | `--fstab F --target T` | ركّب T فقط من الجدول F |
| `findmnt` | `--verify --tab-file F` | افحص الجدول دون mount |
| `findmnt` | `--mountpoint T` | مطابقة الهدف بالضبط |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab04 --dry-run
./scripts/run-lab.sh lab04 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| الفحص | المتوقع | الفعلي (2026-12-11) |
|---|---|---|
| source/target/fstype | القسم / مجلد المختبر / ext4 | PASS |
| الخيارات | ro,nodev,nosuid,noexec,noatime | PASS (5 فحوص) |
| الكتابة على ro | مرفوضة (EROFS) | PASS (فحص حي + المسجل) |
| بيانات rw بعد remount/umount/mount | sha256 ثابت | PASS |
| `findmnt --verify` | rc 0 | PASS |
| `/etc/fstab` | sha256 ثابت، الـ UUID غير موجود | PASS |
| المجموع | 15 | **PASS 15/15** |

## Cleanup
`umount` عادي فقط بعد التحقق من المصدر والهدف؛ لا `-l` ولا `-f`.

## سؤال المراجعة
لماذا `mount --fstab copy --target dir` أأمن من `mount -a` في مختبر؟

## الإجابة
`mount -a` يركّب كل مدخلات `/etc/fstab` غير المركّبة، وقد يشمل أجهزة حقيقية. `--fstab ... --target` يقرأ جدول المختبر فقط ويركّب هدفاً واحداً محدداً.
