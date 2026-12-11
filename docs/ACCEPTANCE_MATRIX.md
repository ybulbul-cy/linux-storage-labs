# ACCEPTANCE MATRIX — v1.0.0

الحالات المعتمدة (SRS §10): NOT STARTED، IMPLEMENTED، PASS، FAIL، NOT EXECUTED.
**PASS** هنا يعني أن كل اختبارات قبول البند نُفّذت فعلياً ونجحت. الأدلة في `docs/evidence/` (تاريخ 2026-12-11).

## المتطلبات الوظيفية
| ID | المتطلب | التنفيذ | الاختبارات | الدليل | الحالة |
|---|---|---|---|---|---|
| FR-01 | فصل أمان ومقدمات | `guide/00-safety.md`، `scripts/preflight.sh` (`--confirm-disposable-vm`) | D-GUIDE-00-safety، I-PF-NOCONF، u_script_needs_confirm | docs-results.tsv، integration-results.tsv | PASS |
| FR-02 | شرح نموذج التخزين | `guide/01-storage-model.md` | D-GUIDE-01-storage-model، D-ANS-01 | docs-results.tsv | PASS |
| FR-03 | اكتشاف read-only | `labs/lab01`، `guide/02-inspection.md` | I-LAB01 (10/10)، I-RES01 | lab01 report | PASS |
| FR-04 | Preflight | `scripts/preflight.sh` | TC-01 u_preflight_missing_tool، I-PF-READY، I-PF-NOCONF | unit/integration results | PASS |
| FR-05 | إدارة registry | `common.sh` sl_reg_* + schema | u_reg_* (13 حالة)، u_state_dir_open، u_static_state_never_sourced | unit-results.tsv | PASS |
| FR-06 | LAB-02 partition | `labs/lab02`، sl_image_partition_gpt، sl_loop_partitions | I-LAB02 (12/12)، u_partition_not_child، u_partition_attached_image | lab02 report | PASS |
| FR-07 | LAB-03 ext4 | `labs/lab03`، sl_mkfs_ext4 | TC-04 I-LAB03 (8/8)، u_unregistered_part | lab03 report | PASS |
| FR-08 | LAB-04 mount/fstab | `labs/lab04`، `fixtures/fstab.lab`، sl_render_fstab، sl_mount_from_tab | TC-05/TC-06 I-LAB04 (15/15)، u_fstab_* | lab04 report | PASS |
| FR-09 | LAB-05 permissions | `labs/lab05`، sl_as_in، sl_free_id | TC-07 I-LAB05 (31/31) | lab05 report | PASS |
| FR-10 | LAB-06 LVM | `labs/lab06`، sl_build_lvm، sl_pv/vg/lv_create، sl_check_vg | I-LAB06؛ TC-09 lvm-foreign.sh (metadata فعلي)؛ u_vg_*؛ I-FR14 | integration-results.tsv | **NOT EXECUTED** — لا device-mapper في بيئة البناء |
| FR-11 | LAB-07 grow | `labs/lab07`، sl_lv_extend، sl_fs_grow_online | TC-08 I-LAB07؛ u_lv_shrink_refused، u_lv_overfree_refused (mock) | integration-results.tsv | **NOT EXECUTED** — نفس السبب |
| FR-12 | LAB-08 backup/restore | `labs/lab08` | TC-10 I-LAB08 (11/11) | lab08 report | PASS |
| FR-13 | LAB-09 troubleshooting | `labs/lab09`، sl_fsck_readonly | I-LAB09 (26/26)، TC-11 u_fsck_mounted_refused، u_fsck_write_modes | lab09 report | PASS |
| FR-14 | Dry-run | `SL_DRY_RUN` في sl_mut/sl_do/builders | I-FR14، u_dryrun_all_labs، u_dryrun_never_executes | integration/unit results | PASS |
| FR-15 | Verification | `labs/*/verify.sh`، sl_expect/sl_verify_finish | I-LAB01…09 | lab reports | **NOT EXECUTED** — verify لـ LAB-06/07 لم يُشغَّل على حالة حقيقية (7 من 9 PASS) |
| FR-16 | Cleanup | sl_cleanup_all | TC-12 I-TC12-*، TC-13 I-TC13*، I-RES01…09، TC-09، u_cleanup_* | integration-results.tsv | PASS — ملاحظة: خطوة `lvremove` مغطاة بالـ mock والـ dry-run فقط |
| FR-17 | Error handling | exit codes 0/2/3/4/5/6، sl_on_error، trap | u_* (كل حالات الرفض)، I-TC03-*، I-TC12-RC | unit/integration results | PASS |
| FR-18 | Guide exercises | `guide/*.md`، `labs/*/README.md` | D-GUIDE-*، D-ANS-*، D-LAB* (34 حالة) | docs-results.tsv | PASS |

## المتطلبات غير الوظيفية
| ID | المتطلب | التنفيذ | الاختبارات | الدليل | الحالة |
|---|---|---|---|---|---|
| NFR-01 | حماية المضيف | رفض `/dev/*`، allow-list، سلسلة الملكية | u_arg_device، u_script_raw_device، u_mut_not_allowlisted، u_query_write_flags، u_static_no_eval_no_rmrf، I-TC02-* | unit/integration results | PASS |
| NFR-02 | قابلية التكرار | run_id جديد لكل تشغيل، flock | I-NFR02-* (lab02+lab09 معاً)، 9 مختبرات متتالية + I-RES* | integration-results.tsv | PASS |
| NFR-03 | الموارد | preflight ≥3 GiB، ميزانية images ≤2 GiB | u_image_budget، I-PF-READY | unit/integration results | PASS |
| NFR-04 | الاستعادة: hash بعد growth وrestore | LAB-08، LAB-07 | I-LAB08 (restore)، I-LAB07 (growth) | lab08 report | **NOT EXECUTED** — جزء growth لم يُشغَّل؛ restore PASS |
| NFR-05 | ShellCheck/bash -n وmock وVM integration لكل مختبر | `tests/` | lint (0 findings)، unit 69/69، integration | lint-run.txt، unit-run.txt، integration-run.txt | **NOT EXECUTED** — integration لـ LAB-06/07 لم تُشغَّل |
| NFR-06 | التوثيق | flags ومخرجات متوقعة مقابل فعلية في كل README | D-LAB*، D-HONEST-06/07، D-LINKS | docs-results.tsv | PASS |
| NFR-07 | الصلاحيات | registry 0600/0700، base 0700، hooks في test mode فقط، sudoers مثال | u_reg_mode_644، u_reg_perms_on_create، u_base_open_mode، u_state_dir_open، u_hook_* ، u_env_confirm_ignored | unit-results.tsv، docs/INSTALL.md | PASS |
| NFR-08 | التشغيل | preflight يطبع distro/kernel/tool versions؛ TEST_REPORT يوثقها | I-PF-READY | TEST_REPORT §1 | PASS |

## نسبة الإنجاز
- الإجمالي: 18 FR + 8 NFR = **26**.
- PASS: **21**. NOT EXECUTED: **5** (FR-10، FR-11، FR-15، NFR-04، NFR-05). FAIL: **0**.
- النسبة = 21 ÷ 26 × 100 = **80.8%**.

لا يُعلن 100% لأن اختبارات إلزامية (LVM) لم تُنفّذ. كلها تعتمد على سبب واحد في البيئة (device-mapper). تشغيل `run-integration.sh` في VM فيها `dm_mod` هو ما يلزم لنقلها إلى PASS أو FAIL.

## بوابات التسليم (SRS §10)
| البوابة | الحالة |
|---|---|
| تشغيل من بيئة نظيفة وفق README | `RELEASE_CHECK.txt` في مجلد الإصدار |
| الاختبارات الوظيفية والسلبية والأمنية | PASS للنطاق المنفَّذ؛ LVM NOT EXECUTED |
| مخرجات الاستخدام الفعلية | تقارير المختبرات في `docs/evidence/lab-reports/` |
| لا عيب مانع معروف | لا عيب معروف في النطاق المنفَّذ؛ LVM غير محقق |
| اكتمال التوثيق | PASS (docs-check 34/34) |
| أرشيف مصدر قابل لإعادة البناء | tag `v1.0.0` + أرشيف + `SHA256SUMS` |
