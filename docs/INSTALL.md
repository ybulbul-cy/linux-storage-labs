# تجهيز الـ VM (VM setup)

السكربتات **لا تثبّت أي حزمة**. نفّذ الخطوات التالية بنفسك داخل VM تعليمية، لا على جهازك الأساسي.

## 1. الـ VM
- النظام المختبر: **Ubuntu 24.04 LTS** (x86_64). أنظمة أخرى غير مختبرة.
- ذاكرة 2 GiB على الأقل، ومساحة حرة ≥ 3 GiB في `/var/tmp`.
- kernel فيه `loop` و`ext4`، و**device-mapper** (`dm_mod`) لمختبري LVM (06 و07).
- خذ **snapshot** بعد التجهيز وقبل كل lab.

أمثلة إنشاء VM (اختر واحداً، ونفّذه على جهازك أنت بقرارك):
- Multipass: `multipass launch 24.04 --name <اسم-عشوائي> --disk 10G --memory 2G`
- virt-manager / VirtualBox مع صورة Ubuntu Server 24.04 الرسمية.

## 2. الحزم (داخل الـ VM)
```bash
sudo apt-get update
sudo apt-get install --no-install-recommends \
  coreutils util-linux e2fsprogs gdisk parted lvm2 acl jq tar
# للتطوير والاختبارات فقط:
sudo apt-get install --no-install-recommends shellcheck
```
الإصدارات التي اختُبر عليها هذا الإصدار مذكورة في `docs/TEST_REPORT.md`.

## 3. device-mapper (لـ LAB-06/07)
```bash
grep -w device-mapper /proc/devices || sudo modprobe dm_mod
grep -w device-mapper /proc/devices     # يجب أن يطبع سطراً مثل: 252 device-mapper
```
إذا فشل `modprobe` فالـ kernel بلا الوحدة (مثل بعض microVMs السحابية). استخدم VM بـ kernel Ubuntu العادي (`linux-image-generic`). بدون device-mapper يرفض preflight المختبرين 06 و07 بالكود 2، وتعمل بقية المختبرات.

## 4. مكان المستودع والصلاحيات
المختبرات تحتاج root (ما عدا LAB-01). حتى لا يصبح تعديل السكربت طريقاً إلى root:
```bash
sudo install -d -o root -g root -m 0755 /opt/<اسم-عشوائي>
sudo tar -xzf linux-storage-v1.0.0.tar.gz -C /opt/<اسم-عشوائي>
sudo chown -R root:root /opt/<اسم-عشوائي>; sudo chmod -R go-w /opt/<اسم-عشوائي>
```

### مثال sudoers محدود (لا يُثبَّت تلقائياً)
إن أردت تشغيل المختبرات من مستخدم عادي، أضف ملفاً بـ `sudo visudo -f /etc/sudoers.d/<اسم-عشوائي>`:
```
# اسم المستخدم والمسار مثال؛ غيّرهما. المستودع يجب أن يكون root-owned وغير قابل للكتابة لك.
<your-user> ALL=(root) NOPASSWD: /opt/<اسم-عشوائي>/linux-storage/scripts/preflight.sh, /opt/<اسم-عشوائي>/linux-storage/scripts/run-lab.sh
```
لا تمنح `ALL` ولا مسارات قابلة للكتابة من مستخدمك.

## 5. أول تشغيل
```bash
cd /opt/<اسم-عشوائي>/linux-storage
sudo ./scripts/preflight.sh --confirm-disposable-vm
sudo ./scripts/run-lab.sh lab01 --dry-run
sudo ./scripts/run-lab.sh lab02 --confirm-disposable-vm
```

## 6. الاختبارات
```bash
./tests/lint.sh                      # bash -n + ShellCheck
./tests/unit/run-unit.sh             # mock executor، لا يلمس أي جهاز
./tests/docs-check.sh                # أقسام الدليل والروابط
sudo ./tests/integration/run-integration.sh --confirm-disposable-vm   # داخل VM disposable فقط
```
