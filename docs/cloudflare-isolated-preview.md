# إعداد نشر التجربة المعزولة على Cloudflare Pages — Shomoukh Pay

## 1. ضوابط العزل
- **فرع النشر:** `review/frontend-isolated-preview-20261130` فقط؛ لا تربط `main` بالنشر التجريبي.
- **البيئة المستهدفة:** المشروع المعزول `zadypjemjmpmzxvwhwag` فقط (`https://zadypjemjmpmzxvwhwag.supabase.co`).
- **يُمنع منعاً باتاً:** استخدام الإنتاج `abxehyrbqtcbpysthcek` أو مفتاح `service_role` أو لمس أرصدة `sitacarepluse@gmail.com` (`0.00 / 0.00`).

## 2. نطاق واجهة العميل واختبارها
واجهة `tools/wallet-test/index.html` مخصصة حصراً لاختبار مسار العميل في البيئة المعزولة، وتشمل:
- الهجرة `20261130000100` (000100): إنشاء طلبات الخدمة وانتقالات حالتها عبر واجهات RPC المخصصة.
- الهجرة `20261130000200` (000200): شراء القسائم عبر واجهة العميل.
- اختبار العملتين `YER_OLD` و`YER_NEW` كلٌ على حدة، مع تطابق عملة المحفظة والخدمة/التسوية، ودون أي تحويل ضمني بين العملتين.
- رفض بادئتي مفاتيح العمليات المحجوزتين `vch:` و`VCH:`؛ ويُرفض الإدخال غير الصالح في قاعدة البيانات برمز SQLSTATE `22023`.

**خارج نطاق واجهة العميل:** استدعاء مصالحة مزوّد الخدمة `public.service_order_record_reconciliation` المضافة في الهجرة `20261130000400` (000400). هذه الوظيفة ليست مساراً من مسارات واجهة المتصفح، وقد اختُبرت في طبقة قاعدة البيانات ضمن البيئة المعزولة، وفق اختبار الهجرات المعزول. لا تضف استدعاءها إلى الواجهة ولا تعرض بيانات المزوّد أو صلاحيات المصالحة في المتصفح.

## 3. إعدادات Cloudflare Pages
- **Repository:** `maged-qahtan/shomoukh-pay`
- **Preview / Deploy Branch:** `review/frontend-isolated-preview-20261130`
- **Framework preset:** `None`
- **Root directory:** `/`
- **Build command:** `node scripts/generate-runtime-config.mjs`
- **Build output directory:** `tools/wallet-test`

## 4. متغيرات البيئة (Build Environment Variables)
- `SUPABASE_URL` = `https://zadypjemjmpmzxvwhwag.supabase.co`
- `SUPABASE_ANON_KEY` = مفتاح JWT العام من نوع anon الخاص بالمشروع المعزول `zadypjemjmpmzxvwhwag` فقط.
- `APP_ENV` = `isolated`
- `EXPECTED_SUPABASE_PROJECT_REF` = `zadypjemjmpmzxvwhwag`

يرفض مولّد الإعدادات التشغيل ما لم يكن المفتاح JWT صالح البنية، وتكون مطالبة `role` مساوية تماماً `anon` ومطالبة `ref` مساوية تماماً `zadypjemjmpmzxvwhwag`. كما يشترط تطابق رابط المشروع ومرجعه و`APP_ENV=isolated`. وبذلك تُرفض مفاتيح `service_role` و`authenticated` والمفاتيح السرية أو المفاتيح التابعة لأي مشروع آخر.

## 5. حماية الوصول عبر Cloudflare Access قبل مشاركة الرابط
1. في **Cloudflare Zero Trust → Access → Applications → Add an application → Self-hosted**، أضف نطاق `*.pages.dev` وأي نطاق مخصص للتجربة.
2. أنشئ سياسة **Allow** محصورة في البريد الإلكتروني المعتمد فقط، واجعل الرفض افتراضياً لبقية الزوار.
3. اختبر بحساب مستخدم اختباري منفصل في `zadypjemjmpmzxvwhwag`، وتحقق من تبويب `Network` في المتصفح أن جميع طلبات Supabase تتجه إلى `zadypjemjmpmzxvwhwag.supabase.co` فقط.

## 6. حدود التطبيق
هذا الدليل وواجهة الاختبار مخصصان للمعاينة المعزولة فقط. لا يتضمنان تطبيق الهجرات على الإنتاج أو إعداد نشر فعلي أو أي اتصال ببيانات الإنتاج.