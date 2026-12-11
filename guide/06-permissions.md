# 06 — الملكية والصلاحيات وumask وACL (LAB-05)

## الهدف
أن تبني مصفوفة وصول (access matrix) لثلاثة مستخدمين رقميين على filesystem مختبر، وتشرح أثر mode وumask وsetgid وACL.

## المصطلحات
| المصطلح | المعنى |
|---|---|
| owner / group / other | الفئات الثلاث في صلاحيات Unix. |
| `r` `w` `x` | للملف: قراءة/كتابة/تنفيذ. للمجلد: سرد الأسماء/إنشاء وحذف/الدخول (search). |
| umask | قناع يُطرح من الصلاحيات الافتراضية للملفات الجديدة (`666` للملفات، `777` للمجلدات). |
| setgid على مجلد | الملفات الجديدة ترث group المجلد بدل group المنشئ. |
| ACL | قائمة صلاحيات إضافية لمستخدمين أو مجموعات محددة (`setfacl`/`getfacl`). |
| mask (ACL) | الحد الأقصى لصلاحيات مدخلات ACL الإضافية والـ group. |
| numeric UID/GID | هوية رقمية دون حساب في `/etc/passwd`. |

## رسم الطبقات
```
 m-xxxxx/  (0755 root)
 ├── private/   0700  A:ga        A فقط
 ├── shared/    2770  A:gs        A و B (عضو gs)، setgid → الملفات ترث gs
 │    ├── u027  (A, umask 027) → 640
 │    ├── u077  (A, umask 077) → 600
 │    └── from-b(B, umask 007) → group = gs
 ├── public.txt 0644  A:ga        الكل يقرأ، A يكتب
 └── acl/       0700  A:ga  + ACL u:C:rx
      └── doc.txt 0600 A:ga + ACL u:C:r   → C يقرأ، B لا
```
### بديل نصي
داخل الـ mount أربعة عناصر. `private` لـ A وحده. `shared` بصلاحية 2770 لـ A ومجموعة gs التي ينتمي لها B، وبسبب setgid كل ملف جديد فيه يأخذ المجموعة gs. `public.txt` يقرؤه الجميع ويكتبه A. `acl` ومحتواه `doc.txt` مغلقان بالـ mode، لكن ACL يسمح لـ C بالقراءة فقط.

## المقدمات
- root داخل الـ VM، أداة `acl` (setfacl/getfacl)، و`setpriv` من util-linux.
- لا تُنشأ حسابات. يختار السكربت UIDs وGIDs عشوائية بين 300000 و899999 ويتأكد أنها غير مستخدمة (`getent`)، لأن أسماء مثل `alice` أو `test` متوقعة وسهلة التخمين.

## الأوامر
```bash
install -d -m 2770 -o "$UA" -g "$GS" -- shared
setpriv --reuid "$UB" --regid "$UB" --groups "$GS" --inh-caps=-all --bounding-set=-all --no-new-privs -- sh -c 'umask 007; : > shared/from-b'
stat -c '%a %u %g' shared/from-b
setfacl -m "u:$UC:rx" -- acl
setfacl -m "u:$UC:r"  -- acl/doc.txt
getfacl -n -p -- acl/doc.txt
ls -l acl/doc.txt        # علامة + بعد الصلاحيات تعني وجود ACL
```
- `install -d -m MODE -o UID -g GID`: إنشاء مجلد بملكية وصلاحية في خطوة واحدة.
- `setpriv --reuid --regid --groups`: تشغيل أمر بهوية رقمية دون حساب أو كلمة سر. `--inh-caps=-all --bounding-set=-all --no-new-privs` تُسقط كل capabilities الـ root حتى لا تبقى للهوية الجديدة صلاحيات خفية.
- `getfacl -n`: أرقام بدل أسماء؛ `-p`: لا تحذف `/` من البداية.

ملاحظة: مجلد التشغيل نفسه بصلاحية `0700` (root)، فلا يستطيع A أو B أو C عبوره. لذلك تشغّل المكتبة أوامرهم بـ `sl_as_in`، التي تفتح المجلد الهدف كـ root ثم تبدّل الهوية داخله.

## المخرجات المتوقعة
من `docs/evidence/lab-reports/lab05-*.report.txt`:
```
PASS  umask 027 -> new file mode 640 (= 640)
PASS  umask 077 -> new file mode 600 (= 600)
PASS  setgid dir: B's new file inherits group gs
   getfacl acl/doc.txt: user::rw- user:<C>:r-- group::--- mask::r-- other::---
RESULT: PASS (31/31)
```
الأرقام تختلف في كل تشغيل.

## لماذا ومتى
- setgid على مجلد مشترك يمنع ضياع الملكية المشتركة عند عمل فريق.
- ACL عندما تحتاج استثناء لشخص واحد دون إنشاء مجموعة جديدة.
- umask `027` شائع للخدمات: لا شيء لـ other.

## المخاطر
- `chmod -R 777` يكسر عزل المستخدمين. لا تستخدمه.
- ACL قد لا يكون مدعوماً على بعض الـ filesystems؛ يسجل المختبر `acl=unavailable` ويتخطى فحوص ACL بدل الادعاء.

## التحقق
`labs/lab05/verify.sh` ينفّذ كل عملية كالهوية المعنية (`sl_as_in`) ويقارن النتيجة (`yes`/`no`) بالمتوقع: 31 فحصاً.

## Cleanup
يُفصل الـ mount ويُحذف الـ image؛ لا حسابات لحذفها لأن الهويات رقمية فقط.

## سؤال المراجعة
ملف بصلاحية `0600` مالكه A، وأضفت له `setfacl -m u:C:rw`، ثم `chmod 0640`. هل يستطيع C الكتابة؟

## الإجابة
لا. عند وجود ACL، تُصبح خانة group في `chmod` هي الـ mask. `0640` يجعل الـ mask `r--`، فتصبح صلاحية C الفعلية `r--` رغم أن المدخل `rw-` (يظهر `#effective:r--` في `getfacl`).

## المراجع
- `man 1 chmod`, `man 2 umask`, `man 5 acl`, `man 1 setfacl`, `man 1 setpriv` — https://man7.org/linux/man-pages/
