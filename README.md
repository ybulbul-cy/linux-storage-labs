# LAB NOTEBOOK — Linux Storage Administration Guide & Labs (v1.0.0)

دليل عربي عملي ومختبرات متدرجة لتخزين Linux: من block device إلى partitions وfilesystems وmounts وLVM وpermissions وbackup والتشخيص. المصطلحات التقنية بالإنجليزية. كل مختبر يعمل على **ملفات image وloop devices ينشئها بنفسه** داخل VM تعليمية، ويتحقق من كل مورد قبل أي تغيير.

> ⚠️ لا تشغّل المختبرات على جهازك الأساسي أو على أقراص حقيقية. استخدم VM مستقلة مع snapshot. اقرأ [`guide/00-safety.md`](guide/00-safety.md) أولاً.

## البدء السريع (داخل الـ VM)
```bash
# 1) جهّز الـ VM والحزم يدوياً: docs/INSTALL.md
# 2) افحص البيئة (read-only)
sudo ./scripts/preflight.sh --confirm-disposable-vm
# 3) جرّب بدون أي تغيير
sudo ./scripts/run-lab.sh lab02 --dry-run
# 4) شغّل مختبراً: setup → verify → cleanup
sudo ./scripts/run-lab.sh lab02 --confirm-disposable-vm
# 5) أو أبقِه لتستكشف، ثم نظّف
sudo ./scripts/run-lab.sh lab02 --confirm-disposable-vm --keep
sudo ./scripts/run-lab.sh lab02 --confirm-disposable-vm --phase cleanup --workdir /var/tmp/storage-lab/<run_id>
```
تقرير كل verify يُحفظ في `logs/labNN-<run_id>-<timestamp>.report.txt`.

## المحتوى
| الفصل | المختبر | الموضوع |
|---|---|---|
| [00-safety](guide/00-safety.md) | — | الأمان، الحواجز، exit codes |
| [01-storage-model](guide/01-storage-model.md) | — | الطبقات، MB/MiB، sectors |
| [02-inspection](guide/02-inspection.md) | [lab01](labs/lab01/README.md) | lsblk/df/du/findmnt، inodes، sparse |
| [03-partitions](guide/03-partitions.md) | [lab02](labs/lab02/README.md) | image 512 MiB، GPT، loop |
| [04-filesystems](guide/04-filesystems.md) | [lab03](labs/lab03/README.md) | ext4، LABEL/UUID، superblock، links |
| [05-mounts-fstab](guide/05-mounts-fstab.md) | [lab04](labs/lab04/README.md) | mount options، ro/rw، fstab تجريبي |
| [06-permissions](guide/06-permissions.md) | [lab05](labs/lab05/README.md) | mode، umask، setgid، ACL |
| [07-lvm](guide/07-lvm.md) | [lab06](labs/lab06/README.md) | PV/VG/LV، extents، snapshot ≠ backup |
| [08-capacity](guide/08-capacity.md) | [lab07](labs/lab07/README.md) | lvextend + resize2fs online، لا shrink |
| [09-backup-restore](guide/09-backup-restore.md) | [lab08](labs/lab08/README.md) | tar مع ACL/xattrs، manifest |
| [10-troubleshooting](guide/10-troubleshooting.md) | [lab09](labs/lab09/README.md) | ENOSPC، inodes، EACCES، UUID، fsck -n |

## الأمان باختصار
- لا يُقبل أي `/dev/...` من سطر الأوامر (exit 3).
- كل تغيير يمر عبر `sl_mut` بقائمة أوامر مسموحة؛ كل قراءة عبر `sl_q`.
- registry بـ JSON (`0600`) مع schema، لا يُنفّذ كـ shell أبداً.
- قبل كل تغيير: image inode/device ← loop backing ← partition parent ← UUID ← mount داخل المجلد ← VG بلا PV خارجي.
- لا `eval`، لا `rm -rf`، لا `wipefs`، لا `mount -a`، لا `umount -l/-f`، لا fsck إصلاحي، لا تعديل `/etc/fstab`.
- أسماء عشوائية لكل مورد، وهويات UID/GID رقمية عشوائية بلا حسابات.

## الاختبارات
```bash
./tests/lint.sh
./tests/unit/run-unit.sh
./tests/docs-check.sh
sudo ./tests/integration/run-integration.sh --confirm-disposable-vm
```

## حالة الإصدار
| | |
|---|---|
| Unit | 69/69 PASS |
| Docs | 34/34 PASS |
| Integration (VM) | 44 PASS، 0 FAIL، 2 NOT EXECUTED |
| المختبرات | 7 PASS (01–05، 08، 09)؛ LAB-06/07 **NOT EXECUTED** (لا device-mapper في بيئة البناء) |
| نسبة الإنجاز (SRS §10) | **80.8%** (21 من 26) |

التفاصيل: [`docs/TEST_REPORT.md`](docs/TEST_REPORT.md) و[`docs/ACCEPTANCE_MATRIX.md`](docs/ACCEPTANCE_MATRIX.md). البنية: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). المواصفات: [`docs/SRS.md`](docs/SRS.md).

## لقطات شاشة

لقطات من تشغيل حقيقي بتاريخ 2026-12-11 على VM سحابية مؤقتة (Ubuntu 24.04.5، kernel 6.18، loop devices حقيقية). الـ VM فيها container، لذلك استُخدم الخيار الموثق `--allow-container-in-vm`. النصوص مأخوذة من مخرجات الأوامر كما هي، مع اختصار القيم الطويلة (hashes) وإخفاء أسطر التوقيت فقط.

| | |
|---|---|
| ![preflight](docs/screenshots/01-preflight.png) **preflight**: إصدارات الأدوات، المساحة، الصلاحيات | ![refusals](docs/screenshots/02-safety-refusals.png) **حواجز الأمان**: رفض `/dev/vda` والـ symlink ودون تأكيد (exit 3) |
| ![lab02](docs/screenshots/03-lab02-gpt-on-loop.png) **LAB-02**: GPT داخل image على loop، ثم cleanup | ![lab03](docs/screenshots/04-lab03-ext4.png) **LAB-03**: ext4 وLABEL/UUID وsuperblock |
| ![lab08](docs/screenshots/05-lab08-backup-restore.png) **LAB-08**: backup/restore مع manifest وACL وhard links | ![lab09](docs/screenshots/06-lab09-troubleshooting.png) **LAB-09**: ENOSPC، inodes، EACCES، UUID خاطئ، fsck -n |

![tests](docs/screenshots/07-test-suites.png)
**الاختبارات**: lint 0 findings، unit 69/69، docs 34/34، integration 44 PASS / 0 FAIL / 2 NOT EXECUTED (LAB-06/07 تحتاج device-mapper غير المتوفر في kernel هذه البيئة).

## المراجع
- Linux man-pages: https://man7.org/linux/man-pages/
- util-linux: https://github.com/util-linux/util-linux
- LVM2: https://sourceware.org/lvm2/
- Ubuntu documentation: https://documentation.ubuntu.com/

الملفات تعمل بدون إنترنت؛ الروابط للمراجع فقط.
