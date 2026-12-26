# تغییرات نسخهٔ 0.9.38+60

تاریخ: 2026-12-26

## دو موتور JSON API با اولویت برای کشف منابع

- `ihack` روی `https://search.ihack.uk/api/v1/search?q=…` و `edgesearch` روی
  `https://edgesearch.alisportrst.workers.dev/api/v1/search?q=…` به registry داخلی
  هوش جستجوگر ۲ اضافه شدند. این دو host مستقل هستند و فهرست موتورهای underlying آن‌ها
  متفاوت است؛ یکی به‌جای دیگری جایگزین نشده است.
- `FinderProvider.preferred` افزوده شد. در tier سالم، این دو موتور قبل از موتورهای
  معمولی انتخاب می‌شوند و بین خود با کمترین نوبت پرسش اخیر می‌چرخند. در صورت خطای شبکه،
  وضعیت غیر-200، چالش یا JSON نامعتبر، cooldown موجود باعث انتخاب موتور سالم بعدی و
  سپس fallback به موتورهای ثبت‌شدهٔ دیگر می‌شود.
- parser اختصاصی برای قرارداد `results: [{title, url, snippets[], engines[]}]` اضافه
  شد؛ آرایهٔ `snippets` در متن نتیجه استفاده می‌شود. پاسخ خالی با `results: []` جواب
  صادقانهٔ «نتیجه‌ای نیست» محسوب می‌شود، نه خطای provider.
- چون این APIها `site:` را تضمین نمی‌کنند، برای پرسش‌های `site:` انتخاب نمی‌شوند.
  دو host جدید نیز از فهرست منابع/سایت‌های جستجوگر حذف شدند تا لینک خود موتور به‌عنوان
  منبع کالا ثبت نشود.

## تست و اسناد

- در `test/source_finder_test.dart` آزمون آفلاین registry، URLها، parser هر دو provider،
  `snippets`، رد لینک خود موتور، JSON نامعتبر/شکل نادرست/HTTP خطا و ترتیب fallback
  اضافه شد.
- README، `docs/SEARCH_INTELLIGENCE.fa.md` و قسمت‌های جاری `docs/DESIGN.fa.md` به
  registry واقعی ۱۱ موتور و قواعد اولویت/fallback به‌روز شدند. بخش‌های تاریخی ۰.۹.۹
  به‌عنوان تاریخچه علامت‌گذاری ماندند.
- workflow موجود دست‌نخورده ماند: jobهای جدا `android-arm` (armeabi-v7a، ۳۲ بیتی) و
  `android-arm64` (arm64-v8a، ۶۴ بیتی) در GitHub Actions ساخته و بررسی می‌شوند.

## اعتبارسنجی

- پیش از تغییر، هر دو endpoint زنده HTTP 200 و JSON با schema ذکرشده برگرداندند و
  engine listهای متفاوت داشتند.
- `git diff --check` در محیط محلی سبز است. ابزار Flutter/Dart در PATH محلی موجود
  نبود؛ نتیجهٔ analyze/test/build محلی ادعاشده نیست.
- GitHub Actions اجرای `51946901475` روی `984b400` و اجرای `51947471322` روی
  `989f23b` سبز شدند: analyze و همهٔ تست‌ها، ساخت جداگانهٔ ARMv7 و ARM64، بررسی
  ABI/OCR/version/امضا و بسته‌بندی artifact در هر دو موفق بودند. جزئیات و هش مخصوص هر run
  در `docs/TEST_REPORT.v0.9.38.fa.md` و `ACTIVITY_CHECKPOINT.fa.md` ثبت شده است.
