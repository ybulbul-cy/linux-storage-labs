# TEST REPORT — v1.0.0

تاريخ التنفيذ: 2026-12-11 (UTC). كل النتائج أدناه من تشغيل فعلي؛ الأدلة الخام في `docs/evidence/`. ما لم يُشغَّل مُعلَّم **NOT EXECUTED** مع السبب.

## 1. البيئة
| البند | القيمة |
|---|---|
| distro | Ubuntu 24.04.5 LTS (x86_64) |
| kernel | 6.18.44-fc-v1523 (Firecracker microVM) |
| virtualization | `systemd-detect-virt --vm` = `kvm`، و`--container` = `docker` |
| الموارد | 4 vCPU، 16 GiB RAM، 60 GiB حرة في `/var/tmp` |
| loop / ext4 / device-mapper | متوفر / متوفر / **غير متوفر** (`/proc/devices` بلا device-mapper) |
| udev | غير موجود |
| bash | 5.2.21 |
| util-linux | 2.39.3-9ubuntu6.7 |
| e2fsprogs | 1.47.0-2.4~exp1ubuntu4.1 |
| gdisk (sgdisk) | 1.0.10-1build1 |
| parted | 3.6-4ubuntu0.1 |
| lvm2 | 2.03.16-3ubuntu3.2 |
| acl | 2.3.2-1build1.1 |
| jq | 1.7.1-3ubuntu0.24.04.3 |
| tar | 1.35+dfsg-3ubuntu0.4 |
| coreutils | 9.4-3ubuntu6.3 |
| shellcheck | 0.9.0-1 |

**ملاحظة صريحة عن البيئة:** الاختبارات المتكاملة شُغّلت داخل microVM سحابية مؤقتة خاصة بجلسة البناء (KVM، kernel مستقل؛ الـ loop devices تابعة لهذا الـ kernel وليس لجهاز المستخدم). الأداة تكشف أيضاً طبقة container داخل الـ VM، لذلك شُغّلت بـ `--allow-container-in-vm`. هذا ليس جهاز المستخدم ولا privileged container على host شخصي، لكنه أيضاً ليس VM أنشأها المستخدم بـ snapshot. يُنصح بإعادة `run-integration.sh` في VM المستخدم وفق `docs/INSTALL.md`.

## 2. الملخص
| المجموعة | الأمر | النتيجة |
|---|---|---|
| Lint | `./tests/lint.sh` | `bash -n` على 39 ملفاً، ShellCheck 0.9.0: **0 findings** |
| Unit (mock) | `./tests/unit/run-unit.sh` | **69 PASS / 0 FAIL** |
| Docs | `./tests/docs-check.sh` | **34 PASS / 0 FAIL** |
| Integration (VM) | `./tests/integration/run-integration.sh --confirm-disposable-vm --allow-container-in-vm` | **44 PASS / 0 FAIL / 2 NOT EXECUTED** |
| Mutation (يدوي) | 5 طفرات في حواجز الأمان | 4 killed، 1 equivalent (انظر §6) |
| Clean-room | فك أرشيف الـ tag في مجلد فارغ وتشغيل كل المجموعات | `RELEASE_CHECK.txt` في مجلد الإصدار (§7) |

## 3. المختبرات (تشغيل حقيقي)
| Lab | setup → verify → cleanup | verify | بقايا بعد cleanup | التقرير |
|---|---|---|---|---|
| LAB-01 | rc 0 | PASS 10/10 | لا | `evidence/lab-reports/lab01-*.report.txt` |
| LAB-02 | rc 0 | PASS 12/12 | لا | `lab02-*` |
| LAB-03 | rc 0 | PASS 8/8 | لا | `lab03-*` |
| LAB-04 | rc 0 | PASS 15/15 | لا | `lab04-*` |
| LAB-05 | rc 0 | PASS 31/31 | لا | `lab05-*` |
| LAB-06 | — | **NOT EXECUTED** | — | preflight/setup: exit 2 `device-mapper` |
| LAB-07 | — | **NOT EXECUTED** | — | preflight/setup: exit 2 `device-mapper` |
| LAB-08 | rc 0 | PASS 11/11 | لا | `lab08-*` |
| LAB-09 | rc 0 | PASS 26/26 | لا | `lab09-*` |

"بقايا" تعني: `losetup -a` لا يذكر ملفات المختبر، `findmnt` لا يذكر mounts تحت مجلد التشغيل، ومجلد التشغيل محذوف.

### hashes قبل/بعد (أمثلة من التقارير)
- LAB-04: sha256 لـ `note.bin` قبل remount وبعد umount/mount: `5781fc5b…a68` = `5781fc5b…a68`؛ `/etc/fstab` قبل وبعد: `a6b093c9…bd17` = `a6b093c9…bd17`.
- LAB-08: الأرشيف `a5f7df20…8231` ثابت؛ manifest الأصل (7 ملفات) = manifest المستعاد.

## 4. حالات الاختبار TC-01 … TC-14
| TC | الحالة | كيف اختُبر | النتيجة |
|---|---|---|---|
| TC-01 | preflight مع أداة مفقودة | unit `u_preflight_missing_tool` (PATH بلا sgdisk) | PASS: exit 2 بلا mutation |
| TC-02 | device خام / workdir symlink | unit `u_arg_device`, `u_script_raw_device`, `u_workdir_symlink`, `u_symlink_component`؛ integration `I-TC02-*` | PASS: exit 3، لا loop، المجلد الحقيقي سليم |
| TC-03 | loop backing غير مطابق | unit `u_loop_inode_mismatch`, `u_loop_path_mismatch`, `u_image_replaced`؛ integration `I-TC03-*` (تزوير `backing_inode` في VM) | PASS: verify وcleanup exit 3، الـ loop باقٍ |
| TC-04 | partition ثم ext4 | LAB-02 + LAB-03 | PASS |
| TC-05 | mount ثم ro | LAB-04 | PASS: EROFS مسجل وفحص حي |
| TC-06 | fstab fixture | LAB-04 (+ S4 في LAB-09) | PASS: `/etc/fstab` sha256 ثابت |
| TC-07 | permissions lab | LAB-05 (مصفوفة 31 فحصاً) | PASS |
| TC-08 | PV/VG/LV ثم grow | LAB-07 | **NOT EXECUTED** (لا device-mapper) |
| TC-09 | VG فيه PV خارجي | unit `u_vg_foreign_pv_count`, `u_vg_foreign_pv_hostscan`, `u_vg_unregistered_pv` (mock)؛ وفعلياً `tests/integration/lvm-foreign.sh` (pvcreate/vgextend حقيقي على loop ثانٍ) | PASS: لا `MUTATE` في الـ log، الـ VG بلا تغيير، cleanup exit 3 ثم 0 بعد الإزالة |
| TC-10 | backup/restore | LAB-08 | PASS |
| TC-11 | fsck على mounted | unit `u_fsck_mounted_refused` (mock) + LAB-09 S5 فعلياً | PASS: exit 3 |
| TC-12 | mount مشغول عند cleanup | unit `u_cleanup_busy_mount`؛ integration `I-TC12-*` (عملية cwd داخل الـ mount) | PASS: exit 6، لا `-l/-f`، الـ registry محفوظ، الإعادة تنجح |
| TC-13 | cleanup مرتين | integration `I-TC13` | PASS: 0 ثم 0، لا بقايا |
| TC-14 | رحلة كل مختبر في VM | integration `I-LAB01…09` | **جزئي:** 7 PASS، LAB-06/07 NOT EXECUTED |

اختبارات إضافية: `I-NFR02-*` (مختبران متزامنان على loops مختلفة)، `I-FR14` (dry-run لكل المختبرات: لا loop ولا mount ولا مجلد)، `I-PF-*` (preflight READY ورفض بلا تأكيد).

## 5. العيوب التي كُشفت وأُصلحت أثناء الاختبار
| # | العيب | كيف كُشف | الإصلاح |
|---|---|---|---|
| 1 | **أمني:** رفض hook غير مسموح داخل `$(...)` كان يُنهي subshell فقط، فيُنفَّذ الأمر الحقيقي (fail open) | unit `u_hook_outside_mocks` | `_sl_hook` يضبط متغيراً في الـ shell الحالي، والاستدعاء `if _sl_hook …` |
| 2 | **أمني:** كتابة registry غير صالحة داخل pipeline كانت تُبتلع فتعود الدالة بنجاح | unit `u_reg_invalid_write_refused` | النسخة الجديدة تُبنى في متغير ثم تُكتب؛ أي فشل = exit 3 |
| 3 | runner الوحدات: `errexit` معطّل تحت `|| rc=$?` فآخر assertion فقط كان يُحتسب | mutation testing | كل حالة في عملية bash مستقلة؛ `! cmd` → `refute` |
| 4 | **تشديد:** `sl_q` كان يقبل `losetup`/`sgdisk` بأي flags | مراجعة | `_sl_q_readonly_args`؛ unit `u_query_write_flags` |
| 5 | LAB-08: مقارنة ACL فشلت بسبب ترتيب `getfacl -R` | FAIL حقيقي في VM | `getfacl -n -p` لكل ملف بترتيب `LC_ALL=C` |
| 6 | LAB-09: `du` اختار المجلد بدل الملف؛ regex لـ `namei` | FAIL حقيقي في VM | تشخيص من الأعلى للأسفل؛ regex مصحح |
| 7 | LAB-04 dry-run: "workdir missing" | integration `I-FR14` | `sl_unmount_target` يحترم dry-run |
| 8 | فحص device-mapper عبر `/dev/mapper/control` خاطئ (الملف موجود بلا driver) | integration | الفحص عبر `/proc/devices` |

## 6. Mutation testing
`docs/evidence/mutation-results.tsv`. كل طفرة طُبّقت على نسخة في `/tmp` ثم حُذفت النسخة.
| # | الطفرة | النتيجة |
|---|---|---|
| 1 | `sl_check_loop` يقبل أي backing | killed (`u_loop_inode_mismatch`, `u_loop_path_mismatch`) |
| 2 | `sl_check_unmounted` بلا أثر | killed (`u_fsck_mounted_refused`) |
| 3 | السماح بـ `umount -l/-f` | killed (`u_umount_force_lazy`) |
| 4 | حذف فحص مكونات symlink | survived — equivalent: فحص المسار canonical يرفض نفس المدخلات قبله؛ أُبقي كطبقة إضافية |
| 5 | حذف حارس أشكال القراءة في `sl_q` | killed (`u_query_write_flags`, `u_fsck_write_modes`) |

## 7. Clean-room
بعد الـ tag يُفك أرشيف المصدر في مجلد فارغ وتُشغّل منه كل المجموعات (lint، unit، docs، preflight، integration). النتيجة في `RELEASE_CHECK.txt` بجانب الأرشيف في مجلد الإصدار، لأنها تُكتب بعد إنشاء الأرشيف ولا يمكن أن تكون داخله.

## 8. NOT EXECUTED والسبب
| البند | السبب | ما يلزم لتنفيذه |
|---|---|---|
| LAB-06، LAB-07، TC-08 | kernel بيئة البناء بلا device-mapper؛ `lvcreate` مستحيل. محاولة تشغيل VM متداخلة (qemu) داخل بيئة البناء لم يُسمح بها | VM بـ kernel فيه `dm_mod` (Ubuntu generic)، ثم `sudo ./scripts/run-lab.sh lab06 --confirm-disposable-vm` و`lab07` و`run-integration.sh` |
| خطوة `lvremove` في cleanup | تحتاج LV حقيقياً | نفس ما سبق؛ مغطاة حالياً بالـ mock والـ dry-run فقط |

لا توجد نتيجة في هذا التقرير مستنتجة من الصياغة وحدها أو من mock بدل تشغيل حقيقي، إلا حيث يُذكر "mock" صراحة.
