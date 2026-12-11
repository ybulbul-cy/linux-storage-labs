# LAB-05 — owner/group/mode وumask وACL

الفصل المرافق: [`guide/06-permissions.md`](../../guide/06-permissions.md)

## المتطلبات المسبقة
- root، `acl`، `util-linux` (setpriv). filesystem المختبر يدعم ACL (ext4 افتراضياً).

## Precondition
- لا حسابات. يختار السكربت 3 UIDs (A, B, C) وGIDين (ga, gs) عشوائياً بين 300000 و899999 ويتأكد بـ `getent` أنها حرة.

## Postcondition
- لا حسابات أُنشئت، ولا ملفات خارج الـ image، والـ image محذوف بعد cleanup.

## الخطوات اليدوية
1. `private/` 0700 لـ A:ga.
2. `shared/` 2770 لـ A:gs (setgid).
3. `public.txt` 0644 لـ A:ga.
4. `acl/` 0700 و`acl/doc.txt` 0600 لـ A، ثم `setfacl -m u:C:rx acl` و`setfacl -m u:C:r acl/doc.txt`.
5. كـ A: `umask 027; : > shared/u027` (→ 640) و`umask 077; : > shared/u077` (→ 600).
6. كـ B بمجموعة gs: `umask 007; : > shared/from-b` → group = gs (وراثة setgid).
7. جرّب القراءة والكتابة والدخول لكل هوية بـ `setpriv`.

## شرح الـ flags
| الأمر | الخيار | المعنى |
|---|---|---|
| `install` | `-d -m -o -g` | مجلد بصلاحية وملكية |
| `setpriv` | `--reuid --regid --groups` | تشغيل بهوية رقمية |
| `setpriv` | `--inh-caps=-all --bounding-set=-all --no-new-privs` | إسقاط صلاحيات root |
| `setfacl` | `-m u:UID:rx` | إضافة مدخل ACL |
| `getfacl` | `-n -p` | أرقام، ومسارات كما هي |

## التشغيل الآلي
```bash
./scripts/run-lab.sh lab05 --dry-run
./scripts/run-lab.sh lab05 --confirm-disposable-vm
```

## المخرجات المتوقعة مقابل الفعلية
| الفحص | المتوقع | الفعلي (2026-12-11) |
|---|---|---|
| الـ UIDs بلا حسابات | نعم ×3 | PASS |
| مصفوفة الوصول (private/shared/public) | كما في الرسم | PASS (13 فحصاً) |
| umask 027 / 077 | 640 / 600 | PASS |
| setgid | from-b group = gs، المجلد 2770 | PASS |
| ACL: C يقرأ ويدخل ولا يكتب؛ B لا | نعم | PASS (7 فحوص) |
| مدخل ACL والـ mask و`+` في ls | موجودة | PASS |
| المجموع | 31 | **PASS 31/31** |

## Cleanup
فصل الـ mount وحذف الـ image؛ لا حسابات لحذفها.

## سؤال المراجعة
لماذا يستطيع B إنشاء ملف في `shared/` رغم أنه ليس المالك؟

## الإجابة
لأن B عضو في gs، وصلاحية group على `shared` هي `rwx` (2770). الكتابة في مجلد (إنشاء ملف) تحتاج `w` و`x` على المجلد، لا ملكيته.
