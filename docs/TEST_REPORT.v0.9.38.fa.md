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

- [ ] اجرای Actions برای این commit در انتظار push است؛ نتیجه و شناسهٔ run پس از تکمیل
  در همین فایل و `ACTIVITY_CHECKPOINT.fa.md` ثبت می‌شود.
- [ ] ساخت جداگانهٔ `armeabi-v7a` (`android-arm`) و `arm64-v8a` (`android-arm64`)،
  بررسی ABI/OCR/version/امضا و artifact هر دو APK.
- تگ و Release در این درخواست خواسته نشده‌اند و ساخته نمی‌شوند.
