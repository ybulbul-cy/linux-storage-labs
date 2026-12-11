# LAB NOTEBOOK — Linux Storage Administration Guide & Labs
## Software Requirements Specification — وثيقة مواصفات متطلبات البرمجيات

| البند | القيمة |
|---|---|
| الإصدار المستهدف | 1.0.0 |
| تاريخ الوثيقة | 2026-12-09 |
| مالك المشروع | Yahia Ahmed Awne Bulbul |
| الحالة | مواصفات تنفيذية؛ لم يبدأ التحقق من التنفيذ |
| التقنيات | Linux VM (Ubuntu LTS مقترحة)، Bash، coreutils، util-linux، e2fsprogs، LVM2، losetup، findmnt، ShellCheck |

> **مرجعية النطاق:** لم يُسترجع الدليل القديم؛ الاسم فقط معروف. هذه وثيقة متطلبات لمشروع توثيق ومختبرات تخزين Linux جديدة، مع سكربتات اختبار آمنة ودليل قابل لإعادة التجربة، لا ادعاء استعادة الأوامر السابقة.

# 1. الهدف والنطاق
دليل عملي عربي لتعلم مكونات التخزين في Linux من block device إلى partitions/filesystems/mounts/LVM/permissions/backup. المنتج ليس مدير أقراص production ولا برنامج استرجاع جنائي؛ هو كتاب Markdown + مختبرات متدرجة + سكربتات setup/verify/cleanup تعمل داخل VM تعليمية مع أجهزة loop من image files قابلة للإزالة. لا استخدام أقراص فعلية أو USB أو أقسام الجهاز المضيف أو root filesystem، ولا أوامر تدمير مباشرة على device اكتشفه السكربت تلقائياً. لا RAID production أو SAN أو تشفير production أو إصلاح أقراص تالفة حقيقية. يغطي أساس ext4 وLVM وfstab داخل sandbox؛ لا تعديلات على fstab الحقيقي. يلزم VM مستقلة ذات snapshot قبل المختبر وsudo للعمليات المحددة. لا تُشغّل المختبرات على الجهاز الأساسي أو هاتف Termux.

# 2. الهيكل وسير الاستخدام
`guide/00-safety.md`, `01-storage-model.md`, `02-inspection.md`, `03-partitions.md`, `04-filesystems.md`, `05-mounts-fstab.md`, `06-permissions.md`, `07-lvm.md`, `08-capacity.md`, `09-backup-restore.md`, `10-troubleshooting.md`؛ `labs/{lab01..lab09}/{README.md,setup.sh,verify.sh,cleanup.sh}`، `scripts/{common.sh,preflight.sh,run-lab.sh}`، `tests/`، `fixtures/`، `logs/` ignored. كل فصل: هدف ومصطلحات ورسم طبقات نصي ومقدمات وأوامر مشروحة ومخرجات متوقعة لا نتائج مختلقة، لماذا/متى، مخاطر، تحقق، cleanup، سؤال مراجعة وإجابته. كل lab يبدأ من حالة معروفة وينتهي دون بقايا، ويمكن تكراره. لا run-all على جهاز غير موثق؛ preflight يرفض التشغيل ما لم يؤكد المشغل أنه في VM مع snapshot، وهذه رسالة أمان لا إثبات كامل بأن البيئة VM.

# 3. المختبرات ومخرجاتها
| المعرف | الهدف والمحتوى | التحقق |
|---|---|---|
| LAB-01 | اكتشاف read-only: lsblk, blkid, df -h/-i, du, findmnt؛ فهم device/partition/fs/mount | الطالب يربط مصدر mount بحجم واستخدام FS، يوضح فرق df وdu وinode |
| LAB-02 | ملف disk image 512MiB، loop mapping، GPT وقسم داخل image فقط | lsblk -J يظهر partition child للـ loop الصحيح؛ partition table يقرأ من image |
| LAB-03 | إنشاء ext4 على قسم lab، label وUUID | blkid يطابق ext4/label/UUID، لا format خارج registry |
| LAB-04 | mount/unmount في مجلد lab، تجربة ro/rw، نموذج fstab منفصل | findmnt يطابق source/target/options؛ ملف fstab تجريبي يفحص دون mount -a على المضيف |
| LAB-05 | owner/group/mode وumask وACL عند توافر ACL | حسابات/IDs تعليمية منفصلة أو test namespace، القراءة والكتابة تتبع السياسة |
| LAB-06 | LVM باستخدام image ثانية 1024MiB وPV/VG/LV باسم run_id فريد، ext4 | pvs/vgs/lvs تُظهر PV المحدد فقط؛ LV mounted داخل lab |
| LAB-07 | توسيع LV ثم ext4 online ضمن free extents؛ مراقبة capacity/inodes | LV/fs يزدادان وتحافظ checksum على ملفات lab؛ لا shrink |
| LAB-08 | backup لملفات lab وrestore في directory منفصل، manifest checksums | hashes والأسماء والملفات المستعادة تطابق الأصل؛ metadata حسب format |
| LAB-09 | تشخيص مساحة ممتلئة/permissions/UUID خاطئ في sandbox؛ fsck read-only على FS unmounted | يحدد السبب ويستعيد الحالة التجريبية؛ لا fsck على mounted filesystem |

كل lab يتضمن prerequisites وpre/postcondition، خطوات manual منطقية ووصف flags، تحقق آلي وتقرير. لعمليات partitions/format/LVM يستخدم المسار الذي أنشأه setup وregistry لا أي `/dev/sd*` أو `/dev/nvme*`. تعليم الفرق بين MB/MiB، logical/physical sector، partition table، filesystem metadata، free blocks/inodes، mount namespace، hard/symbolic links، UUID/LABEL، PV/VG/LV/extents، backups vs snapshots. LVM snapshot ليس backup مستقل؛ no shrink بسبب مخاطر فقد البيانات. مثال fstab يوضح syntax للـ UUID وmount options وpass، محفوظ في `fixtures/fstab.lab` ولا ينقل إلى `/etc/fstab`، تحقق باستخدام `findmnt --verify --tab-file` إذا كانت الأداة تدعم؛ اختبر أي mount عبر مسار lab صريح، لا mount -a. لا تشغيل fsck إصلاحي تلقائياً.

# 4. العقود وحدود الأمان
`./scripts/preflight.sh` يقرأ distro/kernel/tool versions ويفحص available space (≥3GiB) وprivileges، لا يعدل storage؛ `./scripts/run-lab.sh lab03 --workdir /var/tmp/storage-lab/<run_id> --confirm-disposable-vm` ينشئ run_id وregistry بإذن مقيد؛ `--dry-run` يعرض الإجراءات دون أي تغيير. `setup.sh` ينشئ images/mappings، `verify.sh` يقرأ الحالة ويخرج PASS/FAIL، `cleanup.sh` يعكس بالترتيب. Registry يحفظ absolute canonical paths، image inode/device، loop device وbacking file، partition children وmountpoint وVG/LV IDs. ملف state غير قابل للكتابة لمستخدمين آخرين، ولا `source` لملف state كنص shell. JSON أو format بسيط parsed validated. قبل كل mutation، تحقق canonical path ضمن workdir الحقيقي، لا symlink في المسارات الحساسة، loop backing file مطابق للـ inode/path الذي أنشئ، partition descendant للـ loop، ليس mounted خارج lab، VG مكون فقط من PV المسجل، target ليس root، UID والـ registry متطابقان. استخدم `lsblk -J`/`findmnt`/`losetup` structured data؛ لا تعتمد على grep جزئي أو اسم جهاز متغير. fail closed إذا تعذر التحقق. لا تقبل raw block device من CLI إطلاقاً. لا `eval` ولا `rm -rf` واسع ولا wildcard لأجهزة، ولا `wipefs` أو format خارج lab. استخدام `set -euo pipefail` مع handling واضح للخطأ وtrap، arguments quoted، sudo لأوامر محددة فقط؛ لا تنزيل سكربتات من الإنترنت وتشغيلها.

Cleanup: unmount mounts المسجلة بعد التحقق، deactivate/remove LV/VG/PV الخاصة فقط، detach loop الخاصة، حذف images ومجلدات lab فقط بعد التحقق. لا إزالة موارد غير مسجلة، لا `umount -l` أو force افتراضي؛ إذا كان mount مشغولاً يُعلن FAIL ويترك state للتدخل الموثق. التحقق من idempotency: تنظيف مرتين لا يزيل موارد أخرى. exit code 0 نجاح، 2 missing prerequisites/invalid args، 3 safety refusal، 4 command failure، 5 verification failure، 6 cleanup incomplete. تسجل الأوامر المصرح بها وexit codes والـ timestamps دون secrets. لا تحتاج الشبكة بعد تجهيز VM والحزم. دليل install يذكر الحزم المطلوبة ويحدد أوامر distro صراحة، لا يثبّت الحزم تلقائياً على المضيف.

# 5. الاختبار والتوثيق
اختبارات unit لقراءة registry وpath checks ورفض devices/mock runners؛ integration داخل VM disposable فعلاً، لا use privileged container على host؛ ShellCheck و`bash -n` غير كافيين لإثبات التخزين. تقرير كل lab يتضمن kernel/distro versions، أوامر تحقق ونتائج فعلية، hashes قبل/بعد، screenshots/terminal logs من بيئة تعليمية فقط. أمان: رفض symlinks، registry مزور، non-loop، missing permission، wrong backing file، VG غير مملوك، target `/`، mount busy، double cleanup. لا اختبار destructive على host حتى في اختبارات الرفض؛ mock command executor يثبت عدم استدعاء mutator. الهدف التعليمي: الطالب يشرح المعنى ويحل سؤال تشخيصي ويعيد المختبر من snapshot. مخرجات Markdown تعمل بدون إنترنت مع روابط للمراجع وبديل نصي للرسوم. المخرجات الفعلية قد تختلف في UUID وdevice names؛ لا يقارن الدليل literal values.

# 6. المتطلبات الوظيفية

كل متطلب إلزامي ضمن الإصدار المحدد، ومعيار القبول ملزم وقابل للاختبار.

| ID | المتطلب | معيار القبول |
|---|---|---|
| FR-01 | فصل أمان ومقدمات | VM/snapshot/no host disk واضح قبل كل lab |
| FR-02 | شرح نموذج التخزين | device/partition/fs/mount/LVM مترابطة |
| FR-03 | فصل اكتشاف read-only | lsblk/df/du/findmnt ومثال تفسير |
| FR-04 | Preflight | tool versions/space/privilege ورفض بيئة غير مصرح بها |
| FR-05 | إدارة registry | run_id وموارد مملوكة، state مقيد ومتحقق |
| FR-06 | LAB-02 partition | GPT في loop image فقط، تحقق child device |
| FR-07 | LAB-03 ext4 | filesystem وlabel وUUID صحيحة |
| FR-08 | LAB-04 mount/fstab | source/options وملف fstab تجريبي، لا تعديل النظام |
| FR-09 | LAB-05 permissions | أمثلة read/write وumask وACL موثقة |
| FR-10 | LAB-06 LVM | PV/VG/LV ضمن lab منفصل فقط |
| FR-11 | LAB-07 grow | توسيع LV وfilesystem وchecksum ثابت |
| FR-12 | LAB-08 backup/restore | manifest وrestore directory وhash match |
| FR-13 | LAB-09 troubleshooting | diagnose وfsck read-only على unmounted lab |
| FR-14 | Dry-run | لا storage mutation أو حذف |
| FR-15 | Verification | PASS/FAIL آلي لكل lab دون mock نتائج الإنتاج |
| FR-16 | Cleanup | ترتيب عكسي وidempotent ورفض الموارد غير المسجلة |
| FR-17 | Error handling | exit codes وترك state آمن عند الفشل |
| FR-18 | Guide exercises | هدف وخطوات وشرح وتحقق وسؤال وإجابة لكل فصل |

# 7. المتطلبات غير الوظيفية

الأرقام أدناه أهداف هندسية مقترحة، وليست قياسات فعلية.

| ID | المتطلب | معيار القبول |
|---|---|---|
| NFR-01 | حماية المضيف | لا قبول raw devices؛ جميع mutations مقيدة بـ loop registry |
| NFR-02 | قابلية التكرار | مختبران متتاليان ثم cleanup بلا بقايا |
| NFR-03 | الموارد | images ≤2GiB إجمالاً لكل تشغيل، حيز حر ≥3GiB قبل البدء |
| NFR-04 | الاستعادة | hash match لكل بيانات lab بعد growth وrestore |
| NFR-05 | الاختبار | ShellCheck/bash -n وmock tests وVM integration لكل مختبر |
| NFR-06 | التوثيق | شرح flags ومخرجات متوقعة مقابل نتائج فعلية، لا ادعاء تنفيذ |
| NFR-07 | الصلاحيات | sudo محدود، permissions للـ state، لا أسرار أو أجهزة المضيف |
| NFR-08 | التشغيل | توثيق distro/tool versions، دعم Linux VM المختبرة فقط |

# 8. استراتيجية الاختبار والقبول

تُختبر الوحدات المعزولة أولاً، ثم التكامل الحقيقي، ثم رحلة الاستخدام الكاملة في بيئة نظيفة. تُحفظ بيانات الاختبار الاصطناعية في المستودع، وتُشغّل الاختبارات السلبية وحدود الإدخال وأخطاء الموارد.

| ID | الحالة | النتيجة المتوقعة |
|---|---|---|
| TC-01 | preflight مع tool مفقود | رفض بلا mutation |
| TC-02 | طلب device خام أو workdir symlink | safety refusal بلا أمر format |
| TC-03 | registry loop backing غير مطابق | fail closed |
| TC-04 | partition lab ثم ext4 | partition child/UUID وlabel كما هو متوقع |
| TC-05 | mount ثم read-only | findmnt ورفض كتابة ro |
| TC-06 | fstab fixture | verify دون تغيير /etc/fstab |
| TC-07 | permissions lab | access matrix صحيحة |
| TC-08 | PV/VG/LV مملوك ثم grow | حجم يزيد وhash ثابت |
| TC-09 | VG يحتوي PV خارجي (mock) | لا استدعاء mutator |
| TC-10 | backup/restore | manifest hashes match |
| TC-11 | fsck على mounted (mock) | رفض |
| TC-12 | mount busy عند cleanup | لا force، state محفوظ |
| TC-13 | cleanup مرتين | لا mounts/loops/VG متبقية للـ run_id |
| TC-14 | رحلة كل مختبر داخل VM | نتائج فعلية موثقة أو NOT EXECUTED |

يجب أن تحتوي مصفوفة القبول على جميع FR وNFR، ومسارات تنفيذها ومعرفات اختبارات التحقق ودليل النتيجة. لا تقتصر الاختبارات على الجدول أعلاه، فهو الحد الأدنى.

# 9. مراحل التنفيذ المتتابعة

1. كتابة guide/safety وpreflight وregistry مع mock tests.
2. مختبرات inspection وpartition وfilesystem وmount وpermissions.
3. LVM وgrowth مع حواجز الأمان والـ verify.
4. Backup/restore وtroubleshooting وcleanup.
5. VM end-to-end، توثيق نتائج فعلية، مراجعة أمان وإصدار الدليل.

لا تُغلق مرحلة حتى تنجح اختبارات قبولها وتُوثق القيود. لا يُنقل الفشل إلى مرحلة لاحقة من دون توثيق وتعديل الخطة.

# 10. تعريف الإنجاز بنسبة 100%

الإنجاز يعني تنفيذ واختبار جميع المتطلبات الإلزامية في نطاق الإصدار 1.0.0، لا ضمان خلو المنتج من كل عيب مستقبلي. الحالات المعتمدة: NOT STARTED، IMPLEMENTED (لم يتحقق بعد)، PASS، FAIL، NOT EXECUTED. النسبة = عدد FR وNFR التي اجتازت كل اختبارات قبولها ÷ إجمالي FR وNFR × 100. لا يُعلن 100% إن بقي اختبار إلزامي غير منفذ أو فاشل، أو إن لم تتحقق إحدى بوابات التسليم.

بوابات التسليم: تشغيل من بيئة نظيفة وفق README؛ اجتياز الاختبارات الوظيفية والسلبية والأمنية الملائمة؛ التحقق من مخرجات الاستخدام الفعلية؛ عدم وجود عيب مانع معروف؛ اكتمال التوثيق؛ أرشيف مصدر قابل لإعادة البناء. لا تُختلق نتائج ولا يُستبدل الاختبار التشغيلي بفحص الصياغة.

# 11. التسليمات

- دليل Markdown عربي كامل مع رسوم نصية وتمارين وإجابات.
- Bash scripts وfixtures وtest harness وVM setup instructions.
- تقرير pre/post state ونتائج كل lab وcleanup، دون بيانات أجهزة حقيقية.
- `README.md` و`docs/SRS.md` و`docs/ARCHITECTURE.md` و`docs/TEST_REPORT.md` و`docs/ACCEPTANCE_MATRIX.md`، مع الإصدارات المثبتة ونتائج الأوامر والقيود.
- أرشيف الإصدار أو tag `v1.0.0`، وسجل التغييرات و`SHA256SUMS`، دون أسرار أو بيانات حقيقية أو ملفات build غير لازمة.

# 12. المراجع التقنية

- Linux man-pages: https://man7.org/linux/man-pages/ — util-linux: https://github.com/util-linux/util-linux
- LVM2: https://sourceware.org/lvm2/ — Ubuntu documentation: https://documentation.ubuntu.com/

---
**نهاية الوثيقة.**
