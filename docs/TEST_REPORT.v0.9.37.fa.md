# گزارش آزمون نسخهٔ ۰.۹.۳۷ (build 59)

تاریخ: ۲۴ دسامبر ۲۰۲۶ (۱۴۰۵/۱۰/۰۳)

## موضوع این نسخه

- تغییر نشانی پیش‌فرض سرور خارجی به `https://qwen-scanner.qwen-rag.workers.dev/api/sources`.
- مهاجرت خودکار نشانی ذخیره‌شدهٔ قدیمی (`qwen.alisport0.qzz.io` یا مسیر `/api/ironpin`) به نشانی جاری، بدون دست‌زدن به نشانی سفارشی کاربر.

## بررسی زندهٔ سرور (محیط محلی، ۲۰۲۶-۱۲-۲۴)

- `GET https://qwen-scanner.qwen-rag.workers.dev/` → HTTP 200، عنوان صفحه: «آیرون‌پین • سرور هوش جستجوگر ۲».
- `GET https://qwen-scanner.qwen-rag.workers.dev/api/sources` → HTTP 200، `application/json`، حجم ۹۵۶٬۴۴۶ بایت:
  - `format: ironpin-sources-v1` (همان قالبی که `ExternalScanner.fetchSources` می‌پذیرد)، `epoch: 1`، `round: 91`
  - `counts: {total: 994, readable: 855, sites: 508, social: 350, domestic: 136, custom: 173}`
  - kindها: site ‏۵۰۸، telegram ‏۲۱۵، instagram ‏۱۳۰، bale ‏۶۰، rubika ‏۳۹، eitaa ‏۳۳، whatsapp ‏۵، soroush ‏۲، igap ‏۱، gap ‏۱
  - هر ۸۵۵ منبع readable از نوع‌های site/telegram/eitaa/bale/rubika است و هیچ منبع readable بدون URL نیست؛
    نوع‌های دیگر `readable=false` هستند و پیش از نگاشت در اپ حذف می‌شوند.
- نشانی قبلی `https://qwen.alisport0.qzz.io/api/sources` در همان محیط resolve نشد (curl خطای 6: Could not resolve host).

## آزمون‌های کد

- `test/external_scanner_test.dart`:
  - دریافت از ریشهٔ سرور جاری (`https://qwen-scanner.qwen-rag.workers.dev/`) روی مسیر `/api/sources` ریکوئست می‌زند؛
  - مقدار پیش‌فرض دقیقاً برابر `https://qwen-scanner.qwen-rag.workers.dev/api/sources` است و نرمال‌سازی ریشه/مسیر کامل پایدار است؛
  - `resolveExternalScannerUrl`: خالی، `/api/ironpin` روی هر هاست، و هاست دقیق قبلی مهاجرت می‌یابند؛
    نشانی سفارشی و هاستِ صرفاً هم‌پیشوند با هاست قبلی دست‌نخورده می‌مانند؛
  - تست یکپارچهٔ `MarketController.init()`: نشانی قدیمیِ ذخیره‌شده در دیتابیس به نشانی جاری مهاجرت و persist می‌شود.
- ابزار Flutter/Dart در محیط محلی این اجرا در PATH موجود نبود (`flutter: command not found`)، پس
  `flutter analyze` و `flutter test` محلی اجرا نشدند و نتیجه‌ای از اجرای محلی ادعا نمی‌شود؛
  مرجع قطعی، اجرای GitHub Actions روی همین commit است (بخش زیر پس از push تکمیل می‌شود).

## نتایج GitHub Actions

- اجرای **`51578462198`** روی commit `70506b9` سبز شد: هر چهار job موفق بودند —
  «Flutter analysis and tests»، «ARMv7 32-bit (armeabi-v7a)»، «ARM64 64-bit (arm64-v8a)» و «Sign and verify both APKs».
- artifact نهایی `IronPin-0.9.37-release-APKs` با موفقیت آپلود شد.
- بازرسی مستقل محتوای artifact (دانلود و باز کردن هر دو APK خارج از workflow):
  - `IronPin-0.9.37-armeabi-v7a-release.apk`: ‏۱۴٬۳۱۰٬۵۱۳ بایت، SHA-256 ‏`30e262ce690a4ae6b32ebc93fe840cfa08d3cd6a619584058dd15d32c9087e46`؛ فقط `lib/armeabi-v7a/`.
  - `IronPin-0.9.37-arm64-v8a-release.apk`: ‏۱۴٬۸۷۵٬۷۴۹ بایت، SHA-256 ‏`686413445cb345977896561dfdb7e479f4b25438918410a3959c6b5a0f4f968b`؛ فقط `lib/arm64-v8a/`.
  - هر دو APK ‏`libapp.so`، `libflutter.so`، `libtesseract.so` و هر دو دادهٔ `assets/tessdata/fas.traineddata` و `eng.traineddata` را دارند و هش‌ها با `SHA256SUMS.txt` داخل artifact برابرند.
- Release فقط با push تگ `v*` ساخته می‌شود؛ این تغییر روی `main` به‌تنهایی Release نمی‌سازد و تگ در این نوبت push نشد.

## وضعیت

- [x] بررسی زندهٔ هر دو نشانی (قبلی و جاری) با payload کامل
- [x] مهاجرت نشانی ذخیره‌شده با تست واحد و تست یکپارچهٔ init
- [x] اجرای سبز GitHub Actions‏ `51578462198` برای `0.9.37+59` روی `main`؛ هر دو معماری جداگانه ساخته، بررسی و امضا شدند
- [x] بازرسی مستقل artifact و تطبیق SHA-256 هر دو APK با `SHA256SUMS.txt`
- [ ] انتشار تگ `v0.9.37` — انجام نشده؛ درخواستی هم نشده بود
