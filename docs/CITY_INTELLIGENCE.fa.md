# شناسایی شهر منبع — هم‌سازی سرور `qwen-scanner` با سیستم شناسایی IronPin

> نسخهٔ سند: ۱.۰ — ۲۰۲۶-۱۲-۲۶
> طرف سرور: `alisport1384/qwenscanner` نسخهٔ `2.1.0` (`src/place.js`)
> طرف گوشی: `lib/domain/phone_city.dart`, `lib/domain/maps_link.dart`, `lib/domain/geo_city.dart`, `lib/domain/searcher.dart`

## ۱. چرا این سند

در **حالت خارجی**، هوش جستجوگر ۲ روی گوشی خاموش است و فهرست منابع از سرور
(`GET https://qwen-scanner.qwen-rag.workers.dev/api/sources`، قالب `ironpin-sources-v1`) می‌آید.
هر ردیف یک `city` دارد که در `ExternalScanner` به `SourceEndpoint.sellerCity` می‌نشیند و بعد
از آن در `cityMatches` (فیلتر شهر) و در مرتب‌سازی مشهد-اول استفاده می‌شود. اگر سرور نام شهری
بنویسد که در واژگان اپ نیست، اثرش این است که فیلتر شهرِ اپ آن ردیف را هیچ‌وقت پیدا نمی‌کند.
پس **هم‌سازی واقعی یعنی: یک واژگان، یک ترتیب شاهد، یک معنا**.

## ۲. وضعیت پیش از ۲.۱.۰ (شاهد نقض)

- سرور شهر را فقط با `knownCity()` روی «عنوان + نام سایت + خطوط تماس» و با ۴۴ نام ثابت تعیین می‌کرد.
- آدرس نوشته‌شده، لینک نقشه/مختصات، پیش‌شمارهٔ تلفن ثابت و استان هیچ‌کدام دیده نمی‌شدند.
- تلفن همراه با تلفن ثابت هم‌رده شمرده می‌شد (در حالی که `phone_city.dart` صریحاً می‌گوید
  «a mobile number carries no place at all»).
- آزمون زندهٔ ۲۰۲۶-۱۲-۲۶ روی پاسخ واقعی سرور: از ۱۰۱۰ منبع تاییدشده، **۵۵۷ ردیف (۵۵٪) `city = نامشخص`**.

## ۳. آنچه در سرور ساخته شد (خلاصه)

`src/place.js` پورت خط‌به‌خط موتور مکان همین اپ است:

| اپ (Dart) | سرور (JS) |
| --- | --- |
| `phone_city.dart`: `landlineAreas`, `landlineCounties`, `landlineSharedPrefixes`, `mobileOperators`, `knownCities`, `cityLatinNames`, `normalizeIranPhone`, `classifyPhone`, `phonesIn`, `phoneEvidence`, `landlineCityIn` | همان نام‌ها در `src/place.js` |
| `maps_link.dart`: `parseMapsUrl`, `isShortMapsUrl`, `cityInText`, `citiesInText`, `addressIn` | همان‌ها |
| `geo_city.dart` + `geo_cities.g.dart`: `Geo.key`, `Geo.nearest`, `Geo.provinceOf`, `radiusKm`, `metropolisCore = 0.42` | `placeKey`, `nearestCity`, `provinceOf`, همان شعاع و همان ثابت |
| `searcher.dart` `placeOfText`: آدرس ← نقشه ← پیش‌شماره | `resolvePlace` با همان ترتیب |

**اثبات عددی هم‌سازی** (ابزار سرور، قابل تکرار):

```bash
# در مخزن qwenscanner
IRONPIN_DIR=/path/to/IronPin1 node tool/place-parity.mjs
# knownCities app: 131 server: 131 identical: true
# landlineAreas app: 31 server: 31 identical: true
# county tables identical: true
# geo rows app: 832 server: 832 identical: true
# provinces app: 31 server: 31 identical: true
# mobile operator prefixes app: 30 server: 30 identical: true
```

اگر یکی از این جدول‌ها در اپ تغییر کند، ابزار با کد خروج ۱ شکست می‌خورد؛ یعنی هم‌سازی
یک ادعا نیست، یک آزمون است.

## ۴. دو افزودهٔ سرور که اپ نداشت (و چرا به اپ آسیب نمی‌زنند)

1. **پلهٔ «نام سایت/کانال»** — یک ردیف قیمت نام ندارد، ولی یک *منبع* دارد («مشهد فولاد توس»).
   این پله فقط **بعد از** زنجیرهٔ آدرس/نقشه/تلفن استفاده می‌شود و در `city_basis` هم همان‌طور
   ثبت می‌شود؛ محافظ «میلگرد نیشابور = کارخانه نه دفتر» از `_millContext` اپ به ارث رسیده است.
2. **خارج از ایران** — `abroadPlaces` و `foreignCities` (دبی، شارجه، دوحه، کویت، استانبول، اربیل،
   هرات …). کادر مرزی ایران در همان `geo_city.dart` هم شهرهای ساحل خلیج فارس را دربر می‌گیرد؛
   سرور تصمیم را مقایسه‌ای می‌کند (نزدیک‌ترین شهر برنده) و `place_scope = abroad` می‌نویسد.
   اپ این کلید را نمی‌خواند و رفتارش تغییر نمی‌کند.

   > این محور، **مکان فروشنده** است و با «داخلی/خارجی» فهرست‌های finder یکی نیست
   > (تصحیح ۲۰۲۶-۱۲-۲۷): «خارجی» فهرست finder یعنی پلتفرم خارجی محلِ قرارگیری تبلیغ
   > (تلگرام/اینستاگرام/واتساپ)؛ فروشندهٔ ساکن دبی روی ایتا همچنان «داخلی» است و
   > فروشندهٔ تهرانی روی اینستاگرام «خارجی». دو محور هرگز جای هم استفاده نمی‌شوند.

## ۵. قرارداد `ironpin-sources-v1` در ۲.۱.۰

کلیدهای قبلی دست‌نخورده‌اند؛ پنج کلید اختیاری اضافه شده است:

| کلید | نوع | استفاده در اپ |
| --- | --- | --- |
| `city` | string | **مصرف می‌شود** — `SourceEndpoint.sellerCity` → `cityMatches`/مرتب‌سازی |
| `province` | string | فعلاً مصرف نمی‌شود (برای نمایش/فیلتر آینده) |
| `country` | string | فعلاً مصرف نمی‌شود |
| `place_scope` | `iran` \| `abroad` \| `unknown` | فعلاً مصرف نمی‌شود |
| `city_basis` / `city_evidence` | string | شاهد تصمیم (برای بازرسی انسانی در پنل سرور) |

`ExternalScanner.fetchSources` فقط `readable != false` و `city` غیرخالی را لازم دارد؛ ردیف‌های
تازه هیچ‌کدام اجباری نیستند، پس **نسخه‌های منتشرشدهٔ ۰.۹.۳۸ بدون تغییر با سرور ۲.۱.۰ کار می‌کنند**
(آزمون‌های قرارداد `test/external_scanner_test.dart` بدون تغییر سبز می‌مانند چون شکل ورودی عوض نشده است).

## ۶. جریان شهر از سرور تا ردیف قیمت

1. سرور در لحظهٔ کشف، از متن نتیجهٔ جستجو (`serp_text`) و در راستی‌آزمایی از متن صفحه، شهر را با
   زنجیرهٔ شواهد تعیین و روی ردیف منبع می‌نویسد.
2. اپ `city` را در `SourceEndpoint.sellerCity` نگه می‌دارد.
3. هنگام خواندن هر ردیف قیمت، `Searcher` شهر را از متن خودِ پیام/جدول تعیین می‌کند
   (`sellerCity`/`loadingCity`/`loading`)؛ شهر منبع نقش «شهر فعالیت این منبع» را دارد و
   در `cityMatches` به‌عنوان یکی از سه شاهد پذیرفته می‌شود.
4. اگر پیام شهری نگوید و منبع شهر داشته باشد، فیلتر شهرِ اپ همان منبع را زیر آن شهر نشان می‌دهد؛
   اگر هیچ‌کدام نگویند، ردیف «نامشخص» می‌ماند — همان قاعدهٔ «بدون حدس».

## ۷. موتورها

سرور ۲.۱.۰ همان ترتیب اپ (۰.۹.۳۸) را دارد: `ihack` اول، `edgesearch` دوم، و نه موتور ثبت‌شدهٔ
دیگر فقط در صورت خطا/دسترس‌ناپذیری. جزئیات: `docs/SEARCH_INTELLIGENCE.fa.md`.
