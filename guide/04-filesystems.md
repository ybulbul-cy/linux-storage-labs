# 04 — أنظمة الملفات ext4 (LAB-03)

## الهدف
أن تنشئ ext4 على قسم lab مسجّل، بـ LABEL وUUID عشوائيين، وتقرأ الـ superblock دون تعديل.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| superblock | رأس الـ filesystem: الحجم، عدد الكتل والـ inodes، الحالة، الـ UUID. له نسخ احتياطية. |
| magic `0xEF53` | توقيع ext2/3/4 في الـ superblock. |
| block size | حجم كتلة البيانات (4096 B هنا). |
| inode table | جداول ثابتة العدد تُحجز عند `mkfs`؛ عددها يحدد أقصى عدد ملفات. |
| journal | سجل يحمي الـ metadata من التلف عند الانقطاع. |
| UUID | معرّف الـ filesystem؛ يتغير فقط بـ `mkfs` أو `tune2fs -U`. |
| LABEL | اسم قصير (حتى 16 حرفاً في ext4). |
| hard link | اسم إضافي لنفس الـ inode؛ لا يعبر filesystems. |
| symbolic link | ملف صغير يحوي مساراً نصياً؛ قد يشير لأي مكان أو لا شيء. |

## رسم الطبقات
```
 /dev/loopNp1
 ┌────────────┬──────────────┬──────────────┬──────────────────────┐
 │ superblock │ group desc.  │ inode table  │ data blocks …        │
 │ UUID LABEL │ bitmaps      │ inode 12 …   │ محتوى الملفات        │
 └────────────┴──────────────┴──────────────┴──────────────────────┘
 directory entry "a.txt" ──► inode 12 ──► blocks 3301..3302
 hard link "b.txt"       ──► inode 12   (نفس الـ inode، link count = 2)
 symlink "c.txt"         ──► inode 13 يحوي النص "a.txt"
```
### بديل نصي
بداية القسم تحوي الـ superblock مع UUID والـ label، ثم واصفات المجموعات والـ bitmaps، ثم جداول الـ inodes، ثم كتل البيانات. اسم الملف موجود في المجلد ويشير إلى رقم inode، والـ inode يشير إلى الكتل. الـ hard link اسم ثانٍ لنفس الـ inode، أما الـ symlink فهو inode مستقل يحوي مساراً نصياً.

## المقدمات
- قسم مسجّل من LAB-02 (السكربت ينشئه بنفسه)، `e2fsprogs`.

## الأوامر
```bash
mkfs.ext4 -q -L fxxxxxx -U <uuid عشوائي> -- /dev/loopNp1
blkid -p -o export -- /dev/loopNp1          # -p: اقرأ من الجهاز مباشرة لا من cache
dumpe2fs -h -- /dev/loopNp1                 # رأس الـ superblock فقط (-h)، قراءة فقط
findmnt -rn -S /dev/loopNp1                 # يجب ألا يكون مركّباً بعد mkfs
```
- `-q`: بدون مخرجات تفصيلية. `-L`: الـ label. `-U`: UUID نولّده نحن لنسجله في الـ registry قبل الإنشاء.
- `blkid -p`: low-level probe، يتجاوز cache قديم.

## المخرجات المتوقعة
```
PASS  blkid TYPE (= ext4)
   dumpe2fs: block size=4096 block count=130811 inode count=130816 state=clean
PASS  superblock magic is ext2/3/4 (0xEF53) (= 0xEF53)
```
الـ UUID والـ label عشوائيان في كل تشغيل؛ يقارن الـ verify بما في الـ registry، لا بقيمة ثابتة.

## لماذا ومتى
- استخدم `UUID=` أو `LABEL=` في fstab بدل `/dev/...` لأن أسماء الأجهزة تتغير بين الإقلاعات.
- عدد الـ inodes يُحدد عند `mkfs` (`-N` أو `-i`) ولا يُزاد لاحقاً في ext4 إلا بالتوسيع؛ LAB-09 يبني filesystem بـ `-N 1024` ليظهر نفاد الـ inodes.

## المخاطر
- `mkfs` يمسح كل شيء على الجهاز الهدف. المكتبة ترفض إن لم يكن الهدف partition أو LV مسجّلاً، أو إن كان مركّباً، أو إن سُجّل عليه filesystem سابقاً.

## التحقق
`labs/lab03/verify.sh`: TYPE وLABEL وUUID من `blkid` تطابق الـ registry، الحالة `clean`، الـ magic `0xEF53`، UUID الـ superblock يطابق، عدد الـ inodes أكبر من صفر، وغير مركّب في أي مكان.

## Cleanup
سجل الـ filesystem يُزال ثم القسم ثم الـ loop ثم الملف. لا `wipefs` أبداً؛ حذف ملف الـ image يكفي.

## سؤال المراجعة
أنشأت hard link وsymlink لملف، ثم حذفت الملف الأصلي. ماذا يحدث لكل منهما؟

## الإجابة
الـ hard link يبقى صالحاً، لأن الـ inode والبيانات تبقى ما دام link count أكبر من صفر. الـ symlink يصبح مكسوراً (dangling)، لأنه يحوي مساراً نصياً لم يعد موجوداً.

## المراجع
- `man 8 mkfs.ext4`, `man 8 dumpe2fs`, `man 8 blkid`, `man 7 symlink`, `man 2 link` — https://man7.org/linux/man-pages/
- ext4 docs — https://www.kernel.org/doc/html/latest/filesystems/ext4/
