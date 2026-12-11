# LAB-09 — التشخيص وfsck للقراءة فقط

الفصل المرافق: [`guide/10-troubleshooting.md`](../../guide/10-troubleshooting.md)

## المتطلبات المسبقة
- root، `e2fsprogs`، `util-linux` (namei, findmnt, setpriv).

## Precondition
- filesystem صغير 128 MiB بـ `-N 1024 -m 0` (1024 inode، بلا كتل محجوزة).

## Postcondition
- كل سيناريو يعيد الحالة، ثم cleanup كامل بلا بقايا.

## الخطوات اليدوية
1. **S1 ENOSPC:** `dd if=/dev/zero of=s1-xxxx/blob-xxxx.bin bs=1M count=512` يفشل. `df` = 100%. `du -x -d1` يشير لمجلد السيناريو، و`find -printf '%b\t%p'` للملف. احذف الملف المسجل.
2. **S2 inodes:** أنشئ ملفات فارغة حتى الفشل. `df -i` = 100% بينما `df` أقل من 50%. احذفها.
3. **S3 EACCES:** مستخدم B يقرأ `locked/report.txt` فيُرفض. `namei -l` يظهر `drwx------ <uid> <gid> locked`. الإصلاح: `chgrp <gr>` و`chmod 0750` (أقل صلاحية تكفي).
4. **S5 fsck:** `sl_fsck_readonly` على المركّب → رفض exit 3. `umount` ثم `e2fsck -n -f` → rc 0.
5. **S4 UUID:** نسخة fstab بـ UUID خاطئ: `findmnt --verify` يُبلغ، والتركيب مرفوض exit 3. `blkid -p` يعطي الـ UUID الصحيح؛ النسخة المصححة تمر والتركيب ينجح.

## شرح الـ flags
| الأمر | الخيار | المعنى |
|---|---|---|
| `mkfs.ext4` | `-N 1024 -m 0` | 1024 inode، 0% محجوز |
| `du` | `-x -d1` | لا تعبر filesystems، عمق 1 |
| `find` | `-printf '%b\t%p'` | الكتل المخصصة والمسار |
| `namei` | `-l` | صلاحيات كل مكوّن في المسار |
| `e2fsck` | `-n -f` | قراءة فقط، فحص إجباري |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab09 --dry-run
./scripts/run-lab.sh lab09 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| السيناريو | المتوقع | الفعلي (2026-12-11) |
|---|---|---|
| S1 | ENOSPC، 100%، التشخيص يصل للملف، بعد الحذف < 20% | PASS (6) |
| S2 | ENOSPC، IUse 100%، Use < 50%، بعد التنظيف < 10% | PASS (5) |
| S3 | EACCES قبل، namei يحدد السبب، نجاح بعد، المجلد 0750 | PASS (7) |
| S4 | verify يرفض، mount مرفوض 3، المصحح يمر ويُركّب | PASS (5) |
| S5 | رفض على المركّب 3، `-n -f` rc 0 | PASS (3) |
| المجموع | 26 | **PASS 26/26** |

## Cleanup
umount ← loop ← image. لا fsck إصلاحي أبداً.

## سؤال المراجعة
في S2 كانت المساحة متوفرة لكن الكتابة فشلت بـ ENOSPC. كيف تميّز هذه الحالة عن S1 بأمر واحد؟

## الإجابة
`df -i`: في S2 يظهر `IUse%` = 100% بينما `df -h` يظهر مساحة حرة. في S1 العكس: الكتل ممتلئة والـ inodes متوفرة. نفس رسالة الخطأ، وسببان مختلفان.
