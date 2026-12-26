# گزارش آزمون — هم‌سازی با سرور `qwen-scanner` نسخهٔ ۲.۱.۰

- **تاریخ:** ۲۰۲۶-۱۲-۲۶ (Asia/Tehran)
- **موضوع:** شناسایی شهر منبع، دو موتور اولویت‌دار، و سازگاری قرارداد `ironpin-sources-v1`
- **تغییر در کد اپ:** هیچ (تصمیم مستند در `ACTIVITY_CHECKPOINT.fa.md` بخش ۱۶) — هم‌سازی در سمت سرور انجام شد

## ۱. آزمون زندهٔ نقطه‌های پایانی

| درخواست | نتیجه |
| --- | --- |
| `GET https://qwen-scanner.qwen-rag.workers.dev/` | `200` — عنوان «آیرون‌پین • سرور هوش جستجوگر ۲» |
| `GET .../api/health` (پس از deploy) | باید `version: 2.1.0` بدهد (در زمان این گزارش deploy انجام نشده) |
| `GET .../api/status` | `200` — `total_rows=1276`, `ok_total=1010`, `ok_readable=862`, `pending_tasks=17` |
| `GET .../api/sources` | `200` — `format=ironpin-sources-v1`، ۹۶۶٬۲۷۴ بایت، `counts.total=1010` |
| `GET https://qwen.alisport0.qzz.io/` | resolve نشد (`curl 6`) ⇒ نشانی قدیمی مرده است |

## ۲. شکاف اندازه‌گیری‌شده (مبنای درخواست)

توزیع `city` در همان پاسخ زنده:

| شهر | تعداد |
| --- | --- |
| نامشخص | **۵۵۷** |
| اصفهان | ۱۴۲ |
| تهران | ۱۱۹ |
| مشهد | ۸۸ |
| نیشابور | ۱۹ |
| شیراز | ۱۸ |
| تبریز | ۱۰ |
| بناب | ۸ |

۵۵٪ منابع تاییدشده شهر نداشتند؛ علت: واژگان ۴۴ نامی سرور و نبود منطق آدرس/نقشه/پیش‌شماره.

## ۳. آزمون زندهٔ دو موتور اولویت‌دار

| موتور | پرس‌وجو | پاسخ | نتایج | relevance |
| --- | --- | --- | --- | --- |
| `ihack` | قیمت میلگرد مشهد | 200 / partial | ۳۰ | ✅ |
| `ihack` | کانال تلگرام آهن اصفهان | 200 / partial | ۳۰ | ✅ |
| `edgesearch` | قیمت میلگرد مشهد | 200 / partial | ۴۱ | ✅ |
| `edgesearch` | کانال تلگرام آهن اصفهان | 200 / partial | ۴۵ | ✅ |
| `ihack` | `site:t.me قیمت آهن` | 200 | ۳۰ (نتایج `t.me/...`) | ✅ |
| `edgesearch` | `site:t.me قیمت آهن` | 200 | ۳۴ (نتایج `t.me/...`) | ✅ |
| `ihack` | پرس‌وجوی بی‌معنا | 200 | ۱۰ بی‌ربط | ❌ (دروازهٔ relevance لازم است) |

`engine_errors` نمونه: `brave 429`, `yep 403` روی `ihack`؛ `bing no results` روی `edgesearch`
⇒ هر دو متعارف `partial: true` برمی‌گردانند و این «خطا» نیست.

## ۴. اثبات هم‌سازی جدول‌ها (سرور ↔ اپ)

```
$ IRONPIN_DIR=<IronPin1> node tool/place-parity.mjs     # در مخزن qwenscanner
knownCities app: 131 server: 131 identical: true
landlineAreas app: 31 server: 31 identical: true
county tables identical: true lengths: 2197 2197
geo rows app: 832 server: 832 identical: true
provinces app: 31 server: 31 identical: true
mobile operator prefixes app: 30 server: 30 identical: true
place-parity: all six tables identical
```

## ۵. آزمون‌های خودکار سرور

```
$ npm test    # در مخزن qwenscanner
classify.test.js PASS
banks.test.js PASS
place.test.js PASS      ← سوئیت تازه: موبایل/ثابت/شهرستان/مشترک/نقشه/خارج از ایران/آدرس/نام منبع
engines.test.js PASS    ← ۱۱ موتور، ترتیب، قرارداد EdgeSearch، bad_json، http_error
verifier.test.js PASS
finder.test.js PASS     ← mock D1 با ستون‌های تازه، فیلتر شهر، /api/places، backfill
```

## ۶. آزمون‌های اپ

کد اپ تغییر نکرده است؛ `test/external_scanner_test.dart` و `test/source_finder_test.dart`
بدون تغییر باقی مانده‌اند و شکل ورودی قرارداد هم عوض نشده (فقط کلیدهای اختیاری اضافه شده)،
پس نتیجهٔ آن‌ها همان نتیجهٔ run سبز قبلی است. اجرای CI این commit (docs-only) باید سبز بماند.

## ۷. نتیجهٔ CI پس از push

- commit `eebbc08` روی `main`، اجرای **`51974534985`**: هر چهار job **success** —
  «Flutter analysis and tests»، «ARMv7 32-bit (armeabi-v7a)»، «ARM64 64-bit (arm64-v8a)»،
  «Sign and verify both APKs».
- artifact `IronPin-0.9.38-release-APKs` با ۲۹٬۱۸۶٬۹۴۴ بایت ساخته شد (همان اندازهٔ runهای سبز پیشین،
  که تأیید می‌کند این commit فقط اسناد را تغییر داده و کد/نسخه دست‌نخورده است).
- شمارهٔ نسخه تغییر نکرد (`0.9.38+60`) چون هیچ فایل Dart تغییر نکرد؛ تغییرِ نسخه یا Release در این
  درخواست خواسته نشده بود.
