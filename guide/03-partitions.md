# 03 — جداول الأقسام وloop devices (LAB-02)

## الهدف
أن تنشئ ملف image بحجم 512 MiB، وتكتب فيه جدول GPT بقسم واحد، ثم تربطه بـ loop device وتتأكد أن الـ kernel يرى القسم كجهاز ابن للـ loop الصحيح.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| GPT | GUID Partition Table؛ يحفظ نسخة رئيسية في البداية ونسخة احتياطية في نهاية القرص، ويعرّف كل قسم بـ GUID. |
| protective MBR | sector 0 في قرص GPT؛ يمنع الأدوات القديمة من اعتبار القرص فارغاً. |
| type code `8300` | رمز sgdisk لنوع "Linux filesystem". |
| PARTUUID | GUID القسم داخل جدول GPT (يختلف عن UUID الخاص بالـ filesystem). |
| `--partscan` | يطلب من الـ kernel قراءة جدول الأقسام عند ربط الـ loop، فيظهر `/dev/loopNp1`. |

## رسم الطبقات
```
 img-xxxxxx.img (536,870,912 B = 1,048,576 sectors × 512)
 ┌────────┬────────┬──────────── … ────────────┬────────────┐
 │sector 0│ 1..33  │ partition 1: 2048 … 1048542│ backup GPT │
 │ PMBR   │GPT hdr+│ "p....." type 8300         │ (آخر 33)   │
 │        │entries │                            │            │
 └────────┴────────┴──────────── … ────────────┴────────────┘
 losetup --find --show --partscan img  →  /dev/loopN  →  /dev/loopNp1
```
### بديل نصي
الملف مقسّم إلى sectors بحجم 512 بايت. أول sector هو protective MBR، ثم رأس GPT وجدول المدخلات. القسم الأول يبدأ عند sector 2048 وينتهي قبل النسخة الاحتياطية من GPT في آخر القرص. عند ربط الملف بـ loop مع partscan يظهر القسم كجهاز `/dev/loopNp1`.

## المقدمات
- VM مع snapshot، صلاحيات root، أدوات `gdisk` (sgdisk) و`util-linux` (losetup, lsblk, blkid) و`parted` (partprobe).

## الأوامر
الترتيب الذي ينفذه `labs/lab02/setup.sh` عبر المكتبة (لا تكتب أسماء أجهزة بيدك؛ السكربت يأخذها من الـ registry):
```bash
truncate -s 512M img-xxxxxx.img
sgdisk --clear --new=1:1MiB:0 --typecode=1:8300 --change-name=1:pxxxxx -- img-xxxxxx.img
losetup --find --show --partscan -- img-xxxxxx.img      # يطبع /dev/loopN
partprobe -s -- /dev/loopN                              # إعادة قراءة الجدول إن لزم
lsblk -J -o NAME,KNAME,PKNAME,PATH,TYPE,SIZE -- /dev/loopN
sgdisk -p -- img-xxxxxx.img                             # قراءة الجدول من الملف نفسه
```
- `--clear`: ينشئ جدول GPT جديداً فارغاً (يُكتب في **الملف** فقط، قبل ربطه بأي loop).
- `--new=1:1MiB:0`: قسم رقم 1 من 1 MiB حتى آخر مساحة متاحة (`0` = الافتراضي).
- `--typecode=1:8300`: نوع Linux filesystem.
- `--change-name=1:...`: اسم GPT عشوائي (لا أسماء مشهورة).
- `--find --show`: اختر أول loop حر واطبع اسمه.

## المخرجات المتوقعة
من التشغيل الفعلي (`docs/evidence/lab-reports/lab02-*.report.txt`):
```
Number  Start (sector)    End (sector)  Size       Code  Name
   1            2048         1048542   511.0 MiB   8300  pee5vfksx
PASS  lsblk -J shows the partition as child of our loop (= /dev/loop0p1)
PASS  kernel partition size equals table size ((last-first+1)*512) (= 535805440)
```
آخر sector هو 1048542 لأن آخر 33 sector تحجزها النسخة الاحتياطية من GPT.

## لماذا ومتى
- يُكتب الجدول في الملف قبل الربط حتى لا يعمل `sgdisk` على أي block device. المكتبة ترفض الكتابة إن كان الملف مربوطاً بـ loop.
- استخدم GPT للأقراص الحديثة (أكثر من 4 أقسام، أحجام أكبر من 2 TiB، نسخة احتياطية).

## المخاطر
- `sgdisk --clear` على جهاز حقيقي يمسح جدول أقسامه. لهذا لا يمرر المشروع أي `/dev/*` إلى sgdisk.
- أرقام الـ loop متغيرة؛ لا تكتب `/dev/loop0` في سكربت.

## التحقق
`labs/lab02/verify.sh` يتحقق آلياً من: backing file والـ inode للـ loop، الحجم 536870912، قسم واحد يبدأ عند 2048 بنوع 8300 وبالاسم العشوائي، أن الابن من نوع `part` وأبوه هو الـ loop، وأن PARTUUID على الجهاز يساوي GUID في الملف.

## Cleanup
عكسي: إزالة سجل القسم ← `losetup --detach /dev/loopN` بعد التحقق من backing ← حذف ملف الـ image بعد مطابقة inode.

## سؤال المراجعة
لماذا يقارن LAB-02 حجم القسم من الـ kernel مع `(last - first + 1) × 512` وليس مع 512 MiB؟

## الإجابة
لأن القسم لا يغطي القرص كاملاً: يبدأ بعد 1 MiB من المحاذاة وينتهي قبل نسخة GPT الاحتياطية. الحجم الصحيح هو عدد sectors القسم مضروباً بالـ logical sector size، أي `(1048542 − 2048 + 1) × 512 = 535,805,440 B`.

## المراجع
- `man 8 sgdisk`, `man 8 losetup`, `man 8 partprobe` — https://man7.org/linux/man-pages/
- util-linux — https://github.com/util-linux/util-linux
