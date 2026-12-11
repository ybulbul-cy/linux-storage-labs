# 01 — نموذج التخزين في Linux

## الهدف
أن تربط بين الطبقات الخمس: block device، partition table، partition، filesystem، mount، ثم طبقة LVM الاختيارية بينها.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| block device | جهاز يُقرأ ويُكتب على شكل كتل ثابتة الحجم (قرص، loop، LV). يظهر تحت `/dev`. |
| sector | أصغر وحدة يتعامل بها الجهاز. **logical sector** هو ما يعلنه الجهاز للنظام (غالباً 512 B)، و**physical sector** هو حجم الكتابة الحقيقي داخلياً (512 B أو 4096 B). |
| partition table | جدول في بداية القرص (GPT أو MBR) يقسّمه إلى مناطق. |
| partition | منطقة متصلة من القرص يعرضها الـ kernel كجهاز ابن (`/dev/loop0p1`). |
| filesystem | بنية بيانات (ext4 هنا) تنظّم الملفات داخل partition أو LV: superblock وinode tables وblocks. |
| metadata | بيانات تصف البيانات: superblock، inode، directory entries، journal. |
| mount | ربط filesystem بمجلد في شجرة الملفات الواحدة. |
| mount namespace | كل عملية ترى قائمة mounts خاصة بـ namespace الخاص بها؛ الـ containers تستخدم namespace مختلف. |
| LVM | طبقة تجمع أجهزة (PV) في مجمّع (VG) وتقطع منه أجهزة منطقية (LV) قابلة للتوسيع. |

### MB مقابل MiB
- `1 MB = 1000 × 1000 = 1,000,000 B` (نظام عشري، تستخدمه شركات الأقراص).
- `1 MiB = 1024 × 1024 = 1,048,576 B` (نظام ثنائي، تستخدمه أدوات Linux مثل `truncate -s 512M` و`lsblk`).
- لذلك image بحجم `512M` = `536,870,912 B`، وليست `512,000,000 B`. LAB-02 يتحقق من هذا الرقم.

## رسم الطبقات
```
 ملف image (img-xxxxxx.img)  536,870,912 B
   │  losetup --partscan
   ▼
 /dev/loopN            ← block device
   │  GPT: sector 0 = protective MBR، sector 1 = GPT header
   ▼
 /dev/loopNp1          ← partition (من sector 2048 = 1 MiB)
   │  mkfs.ext4 -L <label> -U <uuid>
   ▼
 ext4 filesystem       ← superblock + inode tables + data blocks
   │  mount -o nodev,nosuid,noexec
   ▼
 /var/tmp/storage-lab/<run_id>/m-xxxxx/   ← مجلد في الشجرة

 مع LVM (LAB-06/07):
 /dev/loopN → PV → VG (g......) → LV (v.....) → ext4 → mount
```
### بديل نصي
الملف يُعرض كجهاز loop. على الجهاز جدول GPT فيه partition واحدة تبدأ عند 1 MiB. على الـ partition نُنشئ ext4، ثم نركّبه على مجلد. في LVM يصبح الـ loop كاملاً Physical Volume داخل Volume Group، ومنها نقطع Logical Volume عليه ext4.

## المقدمات
- قرأت `00-safety.md`.
- لا يحتاج هذا الفصل أي تغيير؛ الأوامر أدناه قراءة فقط.

## الأوامر
```bash
lsblk -o NAME,TYPE,SIZE,LOG-SEC,PHY-SEC,FSTYPE,MOUNTPOINTS   # الشجرة وأحجام الـ sector
lsblk -J -o NAME,KNAME,PKNAME,TYPE                          # JSON: الابن يعرف أباه عبر PKNAME
findmnt -T /var/tmp                                          # أي filesystem يحمل هذا المجلد
```
- `-o` يحدد الأعمدة. `LOG-SEC`/`PHY-SEC` هما logical/physical sector.
- `-J` يعطي JSON؛ السكربتات تقرأ JSON بـ `jq` بدل البحث الجزئي بـ grep.
- `findmnt -T PATH` يبحث عن الـ mount الذي يحتوي المسار.

## المخرجات المتوقعة
شكل تقريبي (الأسماء والأحجام تختلف عندك، ولا تقارنها حرفياً):
```
NAME      TYPE SIZE LOG-SEC PHY-SEC FSTYPE MOUNTPOINTS
vda       disk 252G     512     512 ext4   /
loop0     loop 512M     512     512
└─loop0p1 part 511M     512     512 ext4   /var/tmp/storage-lab/<run_id>/m-xxxxx
```

## لماذا ومتى
فهم الطبقات يحدد أي أداة تستخدم: `sgdisk` يعمل على جدول الأقسام، `mkfs`/`tune2fs`/`e2fsck` على الـ filesystem، `mount`/`findmnt` على طبقة الربط، و`pvs`/`vgs`/`lvs` على LVM. أداة على الطبقة الخطأ تعطي نتيجة مضللة أو تتلف بيانات.

## المخاطر
- `mkfs` على الجهاز الأب (`/dev/loop0`) بدل الابن (`/dev/loop0p1`) يمسح جدول الأقسام كاملاً. لذلك يتحقق السكربت أن الهدف ابن للـ loop المسجل (PKNAME).
- الخلط بين MB وMiB يؤدي لحسابات حجم خاطئة عند التوسيع.

## التحقق
```bash
lsblk -J -o NAME,PKNAME,TYPE /dev/loopN | jq '.blockdevices[0].children[] | {name, pkname, type}'
```
يجب أن يكون `type` = `part` و`pkname` = اسم الـ loop.

## Cleanup
لا شيء؛ الفصل قراءة فقط.

## سؤال المراجعة
ملف image حجمه `536870912` بايت. ما حجمه بالـ MiB وبالـ MB؟ ولماذا تبدأ الـ partition عند sector 2048؟

## الإجابة
`536870912 / 1048576 = 512 MiB`، و`536870912 / 1000000 ≈ 536.9 MB`. البداية عند sector 2048 تعني `2048 × 512 = 1 MiB`؛ هذه محاذاة (alignment) تناسب physical sector بحجم 4 KiB وحدود erase blocks في الأقراص الحديثة، وتترك مساحة لجدول GPT في البداية.

## المراجع
- `man 8 lsblk`, `man 5 fstab` — https://man7.org/linux/man-pages/
- Ubuntu documentation — https://documentation.ubuntu.com/
