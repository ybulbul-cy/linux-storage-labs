# 00 — الأمان والمقدمات

> اقرأ هذا الفصل قبل أي lab. كل مختبر في هذا الدليل يغيّر حالة block devices، لذلك صُممت السكربتات لتعمل فقط على موارد أنشأتها بنفسها داخل VM تعليمية.

## الهدف
- أن تعرف أين يُسمح بتشغيل المختبرات وأين لا يُسمح.
- أن تفهم الحواجز التي تمنع السكربتات من لمس قرص حقيقي.
- أن تعرف ماذا تفعل إذا فشل مختبر في منتصفه.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| disposable VM | آلة افتراضية يمكن إتلافها وإعادتها من snapshot دون خسارة. |
| snapshot | نسخة من حالة الـ VM كاملة تعود إليها بعد التجربة. |
| loop device | جهاز block افتراضي (`/dev/loopN`) يعرض ملفاً عادياً كأنه قرص. |
| registry | ملف JSON داخل مجلد التشغيل يسجّل كل مورد أنشأه السكربت. |
| run_id | معرّف عشوائي من 16 حرفاً (base32) لكل تشغيل، ويكون اسم مجلد التشغيل. |
| fail closed | إذا تعذّر التحقق من شيء، يتوقف السكربت ولا يكمل. |

## رسم الطبقات
```
 الجهاز المضيف (Host)          ← ممنوع تماماً
 └── Disposable VM + snapshot   ← هنا فقط
     └── /var/tmp/storage-lab/<run_id>/   (mode 0700)
         ├── .state/registry.json  (0600, JSON, لا يُنفَّذ كـ shell)
         ├── img-xxxxxx.img        ملف image
         │    └── /dev/loopN       loop device مسجّل
         │         └── /dev/loopNp1  partition مسجّل
         │              └── ext4 → m-xxxxx/  mount داخل المجلد
         └── logs (خارج المجلد: <repo>/logs/)
```
### بديل نصي
المختبرات لا تعمل على المضيف. داخل VM مؤقتة لها snapshot، كل تشغيل ينشئ مجلداً خاصاً تحت `/var/tmp/storage-lab` باسم عشوائي. داخل المجلد ملف registry، وملف image يُربط بـ loop device، ثم partition داخل الـ loop، ثم filesystem يُركّب على مجلد داخل نفس مجلد التشغيل.

## المقدمات
1. VM مستقلة (Ubuntu 24.04 LTS هي المختبرة)، وليست جهازك الأساسي ولا Termux.
2. خذ snapshot للـ VM قبل كل lab.
3. ثبّت الحزم المذكورة في `docs/INSTALL.md` يدوياً. السكربتات لا تثبّت شيئاً.
4. شغّل `./scripts/preflight.sh --confirm-disposable-vm` واقرأ تقريره.

## الأوامر
```bash
./scripts/preflight.sh --confirm-disposable-vm          # read-only: إصدارات، مساحة، صلاحيات
./scripts/run-lab.sh lab02 --dry-run                    # يطبع الخطة، لا يغيّر شيئاً
./scripts/run-lab.sh lab02 --confirm-disposable-vm      # setup → verify → cleanup
./scripts/run-lab.sh lab02 --confirm-disposable-vm --keep   # يتوقف بعد verify لتستكشف
./scripts/run-lab.sh lab02 --confirm-disposable-vm --phase cleanup --workdir /var/tmp/storage-lab/<run_id>
```
- `--confirm-disposable-vm`: تأكيد منك أنك داخل VM لها snapshot. هذه رسالة أمان، وليست إثباتاً بأن البيئة VM.
- `--dry-run`: كل أمر تغيير يُطبع بصيغة `[dry-run] would run: ...` ولا يُنفّذ، ولا يُنشأ مجلد.
- `--allow-container-in-vm`: لحالة نادرة مثل بيئتنا المختبرة (microVM يعرّف نفسه أيضاً كـ container). لا تستخدمه داخل container على جهازك.

## المخرجات المتوقعة
- preflight يطبع `READY` عند اكتمال الشروط، ويخرج بالكود 2 إذا نقصت أداة أو مساحة، وبالكود 3 إذا لم تؤكد `--confirm-disposable-vm`.
- `--dry-run` يطبع قائمة أوامر ولا يترك أي loop (`losetup -a` فارغ).

## لماذا ومتى
أوامر مثل `mkfs` أو `sgdisk --clear` تمسح البيانات فوراً. خطأ واحد في اسم جهاز (`/dev/sdb` بدل `/dev/sdc`) قد يمسح قرصاً كاملاً. لذلك:
- لا يقبل أي سكربت مسار `/dev/...` من سطر الأوامر إطلاقاً (exit 3).
- كل تغيير يمر عبر دالة واحدة `sl_mut` بقائمة أوامر مسموحة، وتُسجّل في log.
- قبل كل تغيير يُتحقق من سلسلة الملكية: image (inode/device) → loop (backing file) → partition (parent) → filesystem (UUID) → mount (داخل المجلد).

## المخاطر
| الخطر | الحاجز في المشروع |
|---|---|
| تمرير قرص حقيقي | رفض أي `/dev/*` في الوسائط، وغياب `/dev/sd*` و`/dev/nvme*` من الكود (فحص ثابت في unit tests). |
| مجلد عمل هو symlink | رفض أي symlink في مسار المجلد، والمسار يجب أن يكون canonical تحت `/var/tmp` أو `/tmp`. |
| registry مزوّر | schema validation بـ jq، ومطابقة inode/device للـ image قبل أي أمر. |
| loop أعيد استخدامه لملف آخر | مقارنة backing file وinode مع الـ registry، وإلا رفض (TC-03). |
| fsck على filesystem مُركّب | رفض (TC-11)، وfsck دائماً بـ `-n` (قراءة فقط). |
| mount مشغول أثناء cleanup | لا `umount -l` ولا `-f`؛ يخرج بالكود 6 ويحفظ الـ registry (TC-12). |
| تعديل `/etc/fstab` | لا يُكتب أبداً؛ نسخة fstab داخل المجلد فقط، ولا `mount -a`. |

## التحقق
```bash
losetup -a                                   # لا loops بعد cleanup
findmnt -rn -o TARGET | grep storage-lab     # لا شيء
ls -A /var/tmp/storage-lab                   # فارغ
```

## Cleanup
إذا انقطع مختبر في منتصفه، لا تحذف شيئاً يدوياً. شغّل:
```bash
./scripts/run-lab.sh labNN --confirm-disposable-vm --phase cleanup --workdir /var/tmp/storage-lab/<run_id>
```
الـ cleanup يعكس الترتيب (mount → LV → VG → PV → loop → ملفات) ويزيل فقط ما في الـ registry. إذا خرج بالكود 6 فهناك مورد مشغول: أغلق البرنامج الذي يستخدمه (`fuser -vm <mount>`) ثم أعد cleanup. إن تعذّر كل ذلك، ارجع إلى الـ snapshot.

### Exit codes
| الكود | المعنى |
|---|---|
| 0 | نجاح |
| 2 | أداة/شرط ناقص أو وسائط خاطئة |
| 3 | رفض لأسباب أمان |
| 4 | فشل أمر |
| 5 | فشل التحقق (verify) |
| 6 | cleanup غير مكتمل |

## سؤال المراجعة
لماذا لا يكفي أن يتحقق السكربت من أن اسم الـ loop device (مثل `/dev/loop3`) مطابق لما في الـ registry قبل تنفيذ `mkfs`؟

## الإجابة
لأن أرقام loop devices يعاد استخدامها. إذا فُصل الـ loop ثم رُبط ملف آخر بنفس الرقم، يبقى الاسم مطابقاً لكنه يشير إلى بيانات مختلفة. لذلك يقارن السكربت backing file (المسار الحقيقي) وinode وdevice الخاصة بالـ image مع ما سُجّل عند الإنشاء، ويرفض عند أي اختلاف.

## المراجع
- `man 8 losetup`, `man 8 findmnt` — https://man7.org/linux/man-pages/
- util-linux — https://github.com/util-linux/util-linux
