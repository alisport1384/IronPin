# گزارش آزمون نسخهٔ ۰.۹.۳۸ (build 60)

تاریخ: ۲۰۲۶-۱۲-۲۶

## موضوع

- افزودن `ihack` و `edgesearch` به‌عنوان دو موتور JSON API با اولویت در
  `source_finder`؛ fallback به موتورهای ثبت‌شدهٔ دیگر در صورت دسترس‌ناپذیری.
- parser اختصاصی برای `results[].snippets` و guard برای HTTP غیر-200، JSON نامعتبر و
  شکل نادرست پاسخ.

## آزمون‌های اضافه‌شده

- `test/source_finder_test.dart`: بررسی ۱۱ provider و ترتیب دو provider اول، URL دقیق
  `/api/v1/search` و پارامتر `q`، parser هر دو شناسه، متن `snippets[]`، حذف لینک خود
  موتور، valid-empty response، malformed JSON، wrong JSON shape و status 503.
- آزمون Rotation با MockClient: دو preferred endpoint با 503 رد می‌شوند و درخواست بعدی
  به موتور ثبت‌شدهٔ `ddg` می‌رود.
- `git diff --check` محلی سبز است. Flutter/Dart در محیط محلی در PATH نبودند؛ analyze،
  test و build محلی اجرا نشده‌اند و نتیجهٔ سبز محلی ادعا نمی‌شود.

## نتایج GitHub Actions

- [x] اجرای **`51946901475`** روی commit `984b400` (شامل کد `18a2f8d`) **success** شد:
  «Flutter analysis and tests»، «ARMv7 32-bit (armeabi-v7a)»، «ARM64 64-bit
  (arm64-v8a)» و «Sign and verify both APKs» هر چهار موفق بودند.
- [x] دو APK جداگانه با `--target-platform android-arm` و `--target-platform
  android-arm64` ساخته شدند؛ workflow موجود، بررسی ABI/OCR/version/امضا و artifact را انجام داد.
- artifact `IronPin-0.9.38-release-APKs` شامل این فایل‌هاست:
  - `IronPin-0.9.38-armeabi-v7a-release.apk` — ۱۴٬۳۱۰٬۵۱۳ بایت، SHA-256
    `c53c07d30656c611c4954a2d93a0daf88086461dff09ad8dbb380fae201d9625`؛ فقط `lib/armeabi-v7a/`.
  - `IronPin-0.9.38-arm64-v8a-release.apk` — ۱۴٬۸۷۵٬۷۴۹ بایت، SHA-256
    `f810fa8cc15a15223f8e76bf3c1e07e8e603b43a5532369999efd2d9ee775678`؛ فقط `lib/arm64-v8a/`.
- بازرسی مستقل artifact پس از دانلود: هر دو APK دارای `libapp.so`، `libflutter.so`،
  `libtesseract.so` و هر دو دادهٔ OCR هستند و `sha256sum -c SHA256SUMS.txt` برای هر دو
  `OK` داد.
- [ ] انتشار تگ `v0.9.38` و Release — در این درخواست خواسته نشده و انجام نشده است.
