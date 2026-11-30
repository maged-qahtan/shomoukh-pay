# إعداد نشر التجربة المعزولة على Cloudflare Pages — Shomoukh Pay

## 1. ضوابط العزل
- **فرع النشر:** `review/frontend-isolated-preview-20261130` فقط (يُمنع ربط `main` عند `332ede45433d6caa8d77797b424d889a52955f5e`).
- **البيئة المستهدفة:** المشروع المعزول `zadypjemjmpmzxvwhwag` فقط (`https://zadypjemjmpmzxvwhwag.supabase.co`).
- **يُمنع منعاً باتاً:** استخدام الإنتاج `abxehyrbqtcbpysthcek` أو مفتاح `service_role` أو لمس أرصدة `sitacarepluse@gmail.com` (`0.00 / 0.00`).

## 2. إعدادات Cloudflare Pages
- **Repository:** `maged-qahtan/shomoukh-pay`
- **Preview / Deploy Branch:** `review/frontend-isolated-preview-20261130`
- **Framework preset:** `None`
- **Root directory:** `/`
- **Build command:** `node scripts/generate-runtime-config.mjs`
- **Build output directory:** `tools/wallet-test`

## 3. متغيرات البيئة (Build Environment Variables)
- `SUPABASE_URL` = `https://zadypjemjmpmzxvwhwag.supabase.co`
- `SUPABASE_ANON_KEY` = `<مفتاح anon العام الخاص بالمشروع المعزول zadypjemjmpmzxvwhwag فقط>`
- `APP_ENV` = `isolated`
- `EXPECTED_SUPABASE_PROJECT_REF` = `zadypjemjmpmzxvwhwag`

## 4. حماية الوصول عبر Cloudflare Access قبل مشاركة الرابط
1. في **Cloudflare Zero Trust → Access → Applications → Add an application → Self-hosted**، أضف نطاق `*.pages.dev` وأي نطاق مخصص للتجربة.
2. أنشئ سياسة **Allow** محصورة في البريد الإلكتروني المعتمد فقط، واجعل الرفض افتراضياً لبقية الزوار.
3. اختبر بحساب مستخدم اختباري منفصل في `zadypjemjmpmzxvwhwag`، وتحقق من تبويب `Network` في المتصفح أن جميع الطلبات تتجه إلى `zadypjemjmpmzxvwhwag.supabase.co` فقط.
