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
- [x] اجرای **`51947471322`** روی commit `989f23b` نیز **success** شد و همان چهار job
  ( analyze/tests، ARMv7، ARM64 و packaging ) موفق بودند.
- [x] در هر دو run، دو APK جداگانه با `--target-platform android-arm` و
  `--target-platform android-arm64` ساخته شدند؛ workflow موجود، بررسی ABI/OCR/version/امضا
  و artifact را انجام داد.
- artifact run اول (`51946901475`، artifact `17911024960`):
  - `IronPin-0.9.38-armeabi-v7a-release.apk` — ۱۴٬۳۱۰٬۵۱۳ بایت، SHA-256
    `c53c07d30656c611c4954a2d93a0daf88086461dff09ad8dbb380fae201d9625`؛ فقط `lib/armeabi-v7a/`.
  - `IronPin-0.9.38-arm64-v8a-release.apk` — ۱۴٬۸۷۵٬۷۴۹ بایت، SHA-256
    `f810fa8cc15a15223f8e76bf3c1e07e8e603b43a5532369999efd2d9ee775678`؛ فقط `lib/arm64-v8a/`.
- artifact run دوم (`51947471322`، artifact `17911093958`) نیز با همین نام‌ها و اندازه‌ها
  ساخته شد؛ SHA-256ِ ARM64 `40d6fecbf01002fe27f6e77b03cf14947bb9d14a273819a91b90bfc576d5cd92`
  و ARM32 `f2d75413cf2f4936fec7db4946f55980774e099637a06627044e374bd4f37056` است.
  هش‌ها مخصوص هر run هستند و با هم برابر فرض نشده‌اند.
- بازرسی مستقل هر دو artifact پس از دانلود: هر APK دارای `libapp.so`، `libflutter.so`،
  `libtesseract.so` و هر دو دادهٔ OCR است، فقط معماری خود را دارد و
  `sha256sum -c SHA256SUMS.txt` برای هر دو `OK` داد.
- [ ] انتشار تگ `v0.9.38` و Release — در این درخواست خواسته نشده و انجام نشده است.
