# ARCHITECTURE — بنية المشروع

## 1. الهيكل
```
linux-storage/
├── guide/00-safety.md … 10-troubleshooting.md   الدليل العربي (11 فصلاً)
├── labs/lab01 … lab09/{README.md,setup.sh,verify.sh,cleanup.sh}
├── scripts/
│   ├── common.sh      المكتبة الأساسية: executors، registry، فحوص الملكية، cleanup
│   ├── labkit.sh      أدوات المختبرات: lab_begin، facts، builders، sl_as_in
│   ├── preflight.sh   فحص read-only للبيئة
│   └── run-lab.sh     setup → verify → cleanup لمختبر واحد
├── fixtures/fstab.lab قالب fstab تعليمي
├── tests/
│   ├── lib.sh                 t_record / t_summary
│   ├── lint.sh                bash -n + ShellCheck
│   ├── docs-check.sh          أقسام الدليل والـ READMEs والروابط
│   ├── unit/run-unit.sh       69 حالة على mock executor
│   ├── mocks/mock-exec.sh, mock-query.sh
│   └── integration/run-integration.sh, lvm-foreign.sh   داخل VM فقط
├── docs/   SRS، ARCHITECTURE، INSTALL، TEST_REPORT، ACCEPTANCE_MATRIX، evidence/
└── logs/   (ignored) تقارير التشغيل
```

## 2. تدفق مختبر
```
run-lab.sh labNN --confirm-disposable-vm
  ├─ sl_parse_common_args   يرفض /dev/*، يتحقق من --workdir
  ├─ preflight.sh --lab labNN --quiet   (read-only؛ exit 2/3 يوقف التشغيل)
  ├─ sl_set_workdir   /var/tmp/storage-lab/<run_id عشوائي 16 حرفاً>  (0700)
  ├─ labs/labNN/setup.sh    → builders → sl_mut (كل تغيير)
  ├─ labs/labNN/verify.sh   → sl_q (قراءة فقط) → PASS/FAIL → logs/labNN-<run_id>-<ts>.report.txt
  └─ labs/labNN/cleanup.sh  → sl_cleanup_all (عكسي، من الـ registry فقط)
```
كل phase تأخذ `flock` حصرياً على مجلد التشغيل، فلا تعمل مرحلتان على نفس التشغيل معاً.

## 3. الـ executors
| الدالة | الدور | الحواجز |
|---|---|---|
| `sl_mut CMD ARGS…` | كل تغيير على التخزين | allow-list: `truncate sgdisk losetup partprobe mkfs.ext4 tune2fs mount umount pvcreate vgcreate lvcreate lvextend lvremove vgremove pvremove vgchange resize2fs rm rmdir`؛ يرفض `umount -l/-f`؛ في dry-run يطبع فقط؛ يسجل `MUTATE` وrc في الـ log |
| `sl_q CMD ARGS…` | القراءة | allow-list: `losetup lsblk findmnt blkid pvs vgs lvs stat sgdisk df dumpe2fs e2fsck`؛ لـ `losetup` و`sgdisk` و`e2fsck` تُقبل أشكال القراءة فقط (`--list`، `-p`/`-i`، `-n -f`) |

hooks الاختبار (`SL_EXEC`, `SL_QUERY`) تُقبل فقط مع `SL_TEST_MODE=1` وفقط إذا كان المسار داخل `tests/mocks/` في المستودع؛ غير ذلك exit 3 ولا يُنفّذ الأمر الحقيقي.

## 4. الـ registry
- `<workdir>/.state/registry.json`، الملف `0600` والمجلد `0700`، مالكه الـ UID الذي أنشأه.
- JSON يُقرأ بـ `jq` ويُتحقق منه بـ schema قبل كل استخدام؛ **لا يُنفّذ بـ `source`** أبداً (فحص ثابت).
- كل كتابة: `jq` ينتج النسخة الجديدة ← التحقق ← كتابة ذرية (ملف مؤقت ثم `mv`). فشل التحقق يوقف العملية (exit 3) ولا يكتب.
- الحقول العليا: `schema, run_id, workdir, uid, lab, created, tool, resources[]`. أي مفتاح إضافي مرفوض.

أنواع الموارد:
| kind | الحقول الأساسية |
|---|---|
| image | path, inode, dev, size_mib |
| loop | device, backing, backing_inode, backing_dev |
| partition | device, parent, number |
| filesystem | device, uuid, label |
| mount | source, target |
| pv / vg / lv | device / name, uuid, pvs / name, vg, path |
| dir / file | path |

## 5. سلسلة الملكية (قبل كل تغيير)
```
image   : stat(path) inode+device = registry، المسار canonical داخل workdir، بلا symlink
  loop  : losetup --json: BACK-FILE = image.path و BACK-INO = image.inode و BACK-MAJ:MIN = image.dev
  part  : lsblk -J: TYPE=part و PKNAME = loop المسجل
  fs    : blkid -p UUID = registry
  mount : findmnt: SOURCE مسجل، TARGET داخل workdir، ليس "/"، غير مركّب خارج المختبر
  vg    : pvs --devices: كل PV في الـ VG مسجل، والعدد مطابق؛ فحص ثانٍ بلا --devices لكشف PV خارجي
```
أي استعلام يفشل = رفض (fail closed).

## 6. المسارات
- base: `STORAGE_LAB_BASE` (افتراضياً `/var/tmp/storage-lab`) ويجب أن يكون تحت `/var/tmp` أو `/tmp`، مملوكاً للمستخدم و`0700`.
- workdir = base + run_id يطابق `^[a-z2-7]{16}$`.
- `sl_assert_in_workdir`: المسار canonical (`realpath -m`) يساوي المسار المعطى، داخل workdir، ولا مكوّن symlink.

## 7. الأسماء العشوائية
| المورد | الشكل |
|---|---|
| run_id | 16 حرف base32 |
| image | `img-<6>.img` |
| mount dir | `m-<5>` |
| ext4 label | `f<6>` |
| GPT name | `p<5>` |
| VG / LV | `g<6>` / `v<5>` |
| UID/GID | أرقام حرة في 300000–899999 (`getent`)، بلا حسابات |

لا أسماء مثل `vg0`، `data`، `test`، `alice`، `/mnt/lab`.

## 8. Cleanup
`sl_cleanup_all` يتحقق أولاً من كل السلسلة، ثم يعكس: mount → lv → vg → pv → filesystem/partition (سجلات) → loop → file/dir/image. يزيل كل مورد من الـ registry بعد نجاحه فقط. عند أول فشل يتوقف ويخرج 6 ويحفظ الـ registry. تشغيله مرة ثانية بلا موارد يخرج 0 ولا يلمس شيئاً.

## 9. Exit codes
`0` نجاح، `2` prerequisites/args، `3` safety، `4` command، `5` verify، `6` cleanup incomplete. `sl_on_error` (trap ERR) يحوّل أي خطأ غير متوقع إلى 4 مع رقم السطر.

## 10. قرارات تصميم
- **لا udev في بيئة البناء:** `DM_DISABLE_UDEV=1` عند غياب `/run/udev/control`، و`partprobe` مع انتظار ظهور الابن.
- **التحقق من device-mapper عبر `/proc/devices`** لا عبر `/dev/mapper/control` (قد يوجد الملف بلا driver).
- **runner الوحدات يشغّل كل حالة في عملية bash مستقلة** مع `set -Eeuo pipefail`، لأن `errexit` يتعطل داخل `( … ) || rc=$?`؛ بدون ذلك كان آخر assertion فقط يُحتسب (كُشف بـ mutation testing).
