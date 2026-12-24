# تغییرات نسخهٔ 0.9.37+59

تاریخ: ۱۴۰۵/۱۰/۰۳ (2026-12-24)

## تغییر نشانی سرور خارجی به qwen-scanner روی workers.dev

- نشانی پیش‌فرض سرور منابع خارجی از `https://qwen.alisport0.qzz.io/api/sources` به
  `https://qwen-scanner.qwen-rag.workers.dev/api/sources` تغییر کرد
  (`defaultExternalScannerUrl` در `lib/data/external_scanner.dart`).
  نشانی ریشهٔ سرور: `https://qwen-scanner.qwen-rag.workers.dev/`
- قالب پاسخ عوض نشده است: سرور همچنان `ironpin-sources-v1` برمی‌گرداند و استخراج
  قیمت/OCR طبق روال همیشه روی گوشی انجام می‌شود؛ قیمت آماده از سرور گرفته نمی‌شود.
- سرور قبلی `qwen.alisport0.qzz.io` در زمان بررسی (۲۰۲۶-۱۲-۲۴) دیگر resolve نمی‌شد،
  پس این تغییر برای نصب‌های فعلیِ حالت خارجی ضروری است، نه صرفاً جابه‌جایی نشانی.

## مهاجرت نشانی ذخیره‌شده (persisted setting)

- تغییر صرفِ مقدار پیش‌فرض فقط نصب تازه را جابه‌جا می‌کند؛ نصب یا بکاپی که
  `external.scanner.url` قدیمی را ذخیره کرده باشد همچنان از نشانی ذخیره‌شده می‌خواند.
- `ExternalScanner.resolveExternalScannerUrl` با متمرکز کردن همین منطق (که قبلاً در دو فایل تکرار شده بود)
  فقط این موارد را به پیش‌فرض جاری می‌برد: مقدار خالی، مسیر قدیمی `…/api/ironpin`، و هاست دقیق قبلی
  `qwen.alisport0.qzz.io` (ثابت `legacyExternalScannerHost`).
- هر نشانی سفارشی دیگر — از جمله هاستی که فقط نام هاست قبلی را به‌صورت پیشوند دارد — دست‌نخورده می‌ماند.
- در `MarketController.init()` پس از مهاجرت، نشانی جدید persist می‌شود تا تنظیم و بکاپ‌های بعدی هم جاری باشند؛
  در اسکن پس‌زمینه (`background_scan.dart`) همان تابع بدون persist در هر اجرا حل می‌شود.

## ساخت دو معماری در GitHub Actions

- workflow موجود بدون تغییر باقی ماند: با push روی `main` (و تگ `v*` و `workflow_dispatch`)
  دو job مستقل matrix برای `armeabi-v7a` (`android-arm`) و `arm64-v8a` (`android-arm64`) اجرا می‌شود،
  هر APK شرط «فقط libهای معماری خودش + کتابخانه/دادهٔ OCR + versionName + امضا» را بررسی می‌کند،
  و job نهایی هر دو را با یک کلید امضا و `SHA256SUMS.txt` تحویل artifact می‌دهد. انتشار Release فقط با تگ `v*` انجام می‌شود.

## اسناد

- README، بخش ۲۲ در `docs/DESIGN.fa.md`، `docs/SEARCH_INTELLIGENCE.fa.md` و سربرگ وضعیت جاری در
  `production/PRODUCTION.fa.md` با نشانی جاری به‌روزرسانی شدند و هر دو فایل گزارش
  (`ACTIVITY_CHECKPOINT.fa.md` و `docs/ACTIVITY_AND_CHECKPOINT.fa.md`) با چک‌پوینت این تغییر تکمیل شدند.
- اسناد تاریخی نسخه‌های قبلی (`CHANGES` و `TEST_REPORT` قدیمی) دست نخوردند؛ آن‌ها نشانی سرورِ زمان خود را ثبت کرده‌اند.

## اعتبارسنجی

- بررسی زندهٔ endpoint جاری در تاریخ ۲۰۲۶-۱۲-۲۴: ریشه HTTP 200 با عنوان «آیرون‌پین • سرور هوش جستجوگر ۲»؛
  `GET /api/sources` پاسخ JSON با `format=ironpin-sources-v1`، ‏`round=91`، ‏`epoch=1`،
  مجموع ۹۹۴ منبع و ۸۵۵ منبع readable. منابع readable فقط از نوع‌های site/telegram/eitaa/bale/rubika هستند.
- `https://qwen.alisport0.qzz.io/api/sources` در همان بررسی: خطای resolve هاست (curl 6).
- GitHub Actions اجرای `51578462198` روی commit کد (`70506b9`) سبز شد: تحلیل و همهٔ تست‌ها، ساخت مستقل هر دو معماری، بررسی ABI/OCR/version/امضا و آپلود artifact `IronPin-0.9.37-release-APKs` موفق بودند. بازرسی مستقل artifact هم نشان داد هر APK فقط کتابخانه‌های معماری خودش را دارد و هش SHA-256 آن‌ها با `SHA256SUMS.txt` برابر است. جزئیات در `docs/TEST_REPORT.v0.9.37.fa.md`.
