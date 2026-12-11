# CHANGELOG

## v1.0.0 — 2026-12-11
أول إصدار.

### أُضيف
- دليل عربي من 11 فصلاً (`guide/00`…`10`) بمصطلحات إنجليزية، رسوم نصية مع بديل نصي، وسؤال مراجعة وإجابته لكل فصل.
- 9 مختبرات (`labs/lab01`…`lab09`) لكل منها README وsetup وverify وcleanup.
- مكتبة آمنة (`scripts/common.sh`, `scripts/labkit.sh`): executor واحد للتغييرات بقائمة مسموحة، استعلامات read-only بأشكال وسائط محددة، registry بـ JSON مع schema، سلسلة ملكية image→loop→partition→fs→mount وPV/VG/LV، cleanup عكسي idempotent.
- `scripts/preflight.sh` و`scripts/run-lab.sh` مع `--dry-run` و`--confirm-disposable-vm`.
- اختبارات: lint (bash -n + ShellCheck)، 69 حالة unit على mock executor، docs-check، integration داخل VM، وTC-09 حقيقي على metadata LVM.
- `docs/`: SRS، ARCHITECTURE، INSTALL (VM setup)، TEST_REPORT، ACCEPTANCE_MATRIX، evidence.

### أُصلح أثناء الاختبار
- hook اختبار مرفوض داخل command substitution كان يفشل مفتوحاً (fail open).
- كتابة registry غير صالحة داخل pipeline كانت تُبتلع.
- runner الوحدات كان يحتسب آخر assertion فقط في كل حالة.
- `sl_q` أصبح يرفض flags الكتابة في `losetup`/`sgdisk`/`e2fsck`.

### قيود معروفة
- LAB-06 وLAB-07 (LVM) NOT EXECUTED في بيئة البناء لغياب device-mapper؛ نسبة الإنجاز وفق SRS §10 = 80.8%.
