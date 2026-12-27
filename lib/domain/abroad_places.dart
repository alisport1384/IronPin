import 'geo_city.dart';
import 'market.dart' show latin;

/// Sellers whose place is outside Iran.
///
/// The Iranian city vocabulary (see `maps_link.dart`) answers «این منبع در
/// کدام شهر ایران است؟»; this file answers the only question it cannot:
/// «این منبع داخل ایران فعالیت دارد یا بیرون؟» — a fact the app never needed
/// because it only ever read Iranian prices, and that the external scanner
/// (qwenscanner `place.js`) carries for every discovered source.
///
/// Only names that are not ordinary Persian words are listed, and the words
/// that would misfire are guarded below — «چین» is listed but «آذربایجان» is
/// not (it is also two Iranian provinces); «دوشنبه» is listed but only with
/// «تاجیکستان» beside it (it is also the weekday); «نجف‌آباد» is refused by
/// the compound tail (it is an Isfahan industrial district).
///
/// Ported from qwenscanner `place.js` (2026-12-27, P1) so the داخلی and
/// خارجی engines agree on what «بیرون از ایران» means.
const abroadPlaces = <String, String>{
  'امارات': 'امارات',
  'دبی': 'امارات',
  'شارجه': 'امارات',
  'ابوظبی': 'امارات',
  'عجمان': 'امارات',
  'راس‌الخیمه': 'امارات',
  'فجیره': 'امارات',
  'ترکیه': 'ترکیه',
  'استانبول': 'ترکیه',
  'آنکارا': 'ترکیه',
  'ازمیر': 'ترکیه',
  'بورسا': 'ترکیه',
  'مرسین': 'ترکیه',
  'آنتالیا': 'ترکیه',
  'قونیه': 'ترکیه',
  'عراق': 'عراق',
  'اربیل': 'عراق',
  'سلیمانیه': 'عراق',
  'بغداد': 'عراق',
  'بصره': 'عراق',
  'نجف': 'عراق',
  'کربلا': 'عراق',
  'دهوک': 'عراق',
  'موصل': 'عراق',
  'افغانستان': 'افغانستان',
  'کابل': 'افغانستان',
  'هرات': 'افغانستان',
  'مزار شریف': 'افغانستان',
  'قندهار': 'افغانستان',
  'پاکستان': 'پاکستان',
  'کراچی': 'پاکستان',
  'لاهور': 'پاکستان',
  'اسلام‌آباد': 'پاکستان',
  'پیشاور': 'پاکستان',
  'آلمان': 'آلمان',
  'هامبورگ': 'آلمان',
  'برلین': 'آلمان',
  'دوسلدورف': 'آلمان',
  'مونیخ': 'آلمان',
  'فرانکفورت': 'آلمان',
  'کلن': 'آلمان',
  'اشتوتگارت': 'آلمان',
  'کانادا': 'کانادا',
  'تورنتو': 'کانادا',
  'ونکوور': 'کانادا',
  'مونترال': 'کانادا',
  'کلگری': 'کانادا',
  'اتاوا': 'کانادا',
  'آمریکا': 'آمریکا',
  'هیوستون': 'آمریکا',
  'نیویورک': 'آمریکا',
  'لس‌آنجلس': 'آمریکا',
  'شیکاگو': 'آمریکا',
  'دالاس': 'آمریکا',
  'آتلانتا': 'آمریکا',
  'میامی': 'آمریکا',
  'دیترویت': 'آمریکا',
  'واشنگتن': 'آمریکا',
  'انگلیس': 'انگلیس',
  'لندن': 'انگلیس',
  'بیرمنگام': 'انگلیس',
  'منچستر': 'انگلیس',
  'هلند': 'هلند',
  'روتردام': 'هلند',
  'آمستردام': 'هلند',
  'بلژیک': 'بلژیک',
  'آنتورپ': 'بلژیک',
  'بروکسل': 'بلژیک',
  'سوئد': 'سوئد',
  'استکهلم': 'سوئد',
  'گوتنبرگ': 'سوئد',
  'نروژ': 'نروژ',
  'اسلو': 'نروژ',
  'دانمارک': 'دانمارک',
  'کپنهاگ': 'دانمارک',
  'فنلاند': 'فنلاند',
  'هلسینکی': 'فنلاند',
  'فرانسه': 'فرانسه',
  'پاریس': 'فرانسه',
  'لیون': 'فرانسه',
  'مارسی': 'فرانسه',
  'اتریش': 'اتریش',
  'وین': 'اتریش',
  'سوئیس': 'سوئیس',
  'زوریخ': 'سوئیس',
  'اسپانیا': 'اسپانیا',
  'مادرید': 'اسپانیا',
  'بارسلونا': 'اسپانیا',
  'ایتالیا': 'ایتالیا',
  'روم': 'ایتالیا',
  'مسقط': 'عمان',
  'صحار': 'عمان',
  'قطر': 'قطر',
  'دوحه': 'قطر',
  'کویت': 'کویت',
  'بحرین': 'بحرین',
  'منامه': 'بحرین',
  'عربستان': 'عربستان',
  'ریاض': 'عربستان',
  'جده': 'عربستان',
  'دمام': 'عربستان',
  'اروپا': 'اروپا',
  'روسیه': 'روسیه',
  'مسکو': 'روسیه',
  'گرجستان': 'گرجستان',
  'تفلیس': 'گرجستان',
  'باتومی': 'گرجستان',
  'ارمنستان': 'ارمنستان',
  'ایروان': 'ارمنستان',
  'مالزی': 'مالزی',
  'کوالالامپور': 'مالزی',
  'اندونزی': 'اندونزی',
  'جاکارتا': 'اندونزی',
  'استرالیا': 'استرالیا',
  'سیدنی': 'استرالیا',
  'ملبورن': 'استرالیا',
  'ژاپن': 'ژاپن',
  'توکیو': 'ژاپن',
  'کره جنوبی': 'کره جنوبی',
  'سئول': 'کره جنوبی',
  'چین': 'چین',
  'پکن': 'چین',
  'شانگهای': 'چین',
  'گوانگژو': 'چین',
  'تیانجین': 'چین',
  'تایوان': 'تایوان',
  'ویتنام': 'ویتنام',
  'تایلند': 'تایلند',
  'بانکوک': 'تایلند',
  'هند': 'هند',
  'بمبئی': 'هند',
  'دهلی': 'هند',
  'احمدآباد': 'هند',
  'تاجیکستان': 'تاجیکستان',
  'دوشنبه': 'تاجیکستان',
  'ازبکستان': 'ازبکستان',
  'تاشکند': 'ازبکستان',
  'ترکمنستان': 'ترکمنستان',
  'عشق‌آباد': 'ترکمنستان',
  'قرقیزستان': 'قرقیزستان',
  'قزاقستان': 'قزاقستان',
  'سوریه': 'سوریه',
  'دمشق': 'سوریه',
  'حلب': 'سوریه',
  'لبنان': 'لبنان',
  'بیروت': 'لبنان',
  'مصر': 'مصر',
  'قاهره': 'مصر',
  'اسکندریه': 'مصر',
};

/// A place outside Iran named in a text, with the country it belongs to.
class AbroadHit {
  final String hit, country;
  final int index;
  const AbroadHit(this.hit, this.country, this.index);
}

String _key(String name) => latin(name)
    .replaceAll('آ', 'ی')
    .replaceAll(RegExp('[\u200c\\s-]+'), '')
    .trim();

String _nameBody(String name) => latin(name)
    .split(RegExp('[\u200c\\s]+'))
    .where((part) => part.isNotEmpty)
    .map(_escapeRe)
    .join('[\\u200c\\s]?');

String _escapeRe(String value) =>
    value.replaceAllMapped(RegExp(r'[\^$.*+?()[\]{|]'), (m) => '\\${m[0]}');

final RegExp _abroadPattern = () {
  final names = abroadPlaces.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
  final body = names.map(_nameBody).join('|');
  return RegExp('(?<![\\p{L}])(?:$body)(?![\\p{L}])', unicode: true);
}();

/// «نجف‌آباد»، «کرج‌آباد»: a name that continues as an Iranian compound is
/// the Iranian place, not the abroad one.
final RegExp _compoundTail = RegExp(
    r'^[\s\u200c]?(?:آباد|شهر|آور|کهن|محله|ده|علیا|سفلی)');

/// «هم‌وزن اروپا»، «کیفیت آمریکا»: a standard, never a place of business.
final RegExp _productCompare = RegExp(
    r'(?:هم\s?وزن|هموزن|مشابه|استاندارد|کیفیت|نظیر|رقیب|برند|طرح)\s*$');

/// Every place outside Iran a text really contains, stripped of the false
/// friends. A bare country/continent in free text is a market, not an
/// address; [abroadOfSeller] is the seller-place rule.
List<AbroadHit> abroadHits(String text) {
  final t = latin(text);
  if (t.isEmpty) return const [];
  final out = <AbroadHit>[];
  for (final m in _abroadPattern.allMatches(t)) {
    final hit = m[0]!;
    final after = t.substring(m.end, (m.end + 10).clamp(0, t.length));
    if (_compoundTail.hasMatch(after)) continue;
    final beforeStart = m.start - 30 < 0 ? 0 : m.start - 30;
    if (_productCompare.hasMatch(t.substring(beforeStart, m.start))) continue;
    if (_ambiguousAbroad.contains(hit) && !t.contains('تاجیکستان')) continue;
    out.add(AbroadHit(hit, abroadPlaces[hit] ?? '', m.start));
  }
  return out;
}

/// Names that are also ordinary words: «گزارش دوشنبه» is the weekday, so a
/// bare «دوشنبه» proves nothing without «تاجیکستان» beside it.
const _ambiguousAbroad = {'دوشنبه'};

/// First place outside Iran named in a text, or empty strings.
///
/// A named city («اربیل») is more specific than a country name («عراق») and
/// wins even when the country is written first, because the city is the
/// answer the engine must record.
({String city, String country}) abroadIn(String text) {
  final hits = abroadHits(text);
  if (hits.isEmpty) return (city: '', country: '');
  final city = hits.where((h) => _key(h.hit) != _key(h.country));
  if (city.isNotEmpty) return (city: city.first.hit, country: city.first.country);
  return (city: '', country: hits.first.country.isEmpty
      ? hits.first.hit
      : hits.first.country);
}

/// Words that show the sentence is about the seller, not about the world.
final RegExp _sellerContext = RegExp(
    r'(?:تلفن|تماس|واتساپ|واتس\s?اپ|دفتر|انبار|کارخانه|کارگاه|فروشگاه|شرکت|نمایندگی|آدرس|نشانی|واقع|همراه|شماره|ما\s+در|مادر|تولید|صادرات|واردات|فروش|پخش|ارسال|شعبه)');

/// Abroad as the *seller's own place*, not as a word that happens to appear
/// in the page. A bare country/continent («اروپا»، «آمریکا») in free text is
/// a market, not an address, so from the page text only cities can win — the
/// address line, a maps link (handled before this on the ladder), or a city
/// named in a sentence that is about the seller (phone, office, warehouse,
/// export…).
({String city, String country}) abroadOfSeller(String text,
    {String address = ''}) {
  if (address.isNotEmpty) {
    final fromAddress = abroadIn(address);
    if (fromAddress.city.isNotEmpty || fromAddress.country.isNotEmpty) {
      return fromAddress;
    }
  }
  final t = latin(text);
  if (t.isEmpty) return (city: '', country: '');
  for (final hit in abroadHits(t)) {
    final before = t.substring(
        hit.index - 90 < 0 ? 0 : hit.index - 90, hit.index);
    final end = hit.index + hit.hit.length;
    final after = t.substring(end, (end + 60).clamp(0, t.length));
    if (_key(hit.hit) == _key(hit.country)) continue; // a country name in free text
    if (!_sellerContext.hasMatch(before) && !_sellerContext.hasMatch(after)) {
      continue;
    }
    return (city: hit.hit, country: hit.country);
  }
  return (city: '', country: '');
}

/// The abroad names a text mentions that never reached the answer — they are
/// recorded as «شهر خارجی رد شد» evidence, weighed but lost.
String ignoredAbroad(String text, {required String answerCity,
    required String answerCountry}) {
  final hits = abroadHits(text);
  if (hits.isEmpty) return '';
  final names = <String>[];
  for (final hit in hits) {
    final name = hit.hit;
    if (name == answerCity || name == answerCountry) continue;
    if (!names.contains(name)) names.add(name);
    if (names.length >= 3) break;
  }
  return names.join('، ');
}

// ------------------------------------------------------------ foreign pins ---

/// Populated foreign cities near the Gulf and along the trade routes Iranian
/// steel sellers actually ship to. «نزدیک‌ترین شهر برنده» beats Iran's simple
/// bounding box, which contains the whole coast and would call دبی Iranian.
const foreignCities = <(String name, String country, double lat, double lng)>[
  ('دبی', 'امارات', 25.2048, 55.2708),
  ('شارجه', 'امارات', 25.3463, 55.4209),
  ('ابوظبی', 'امارات', 24.4539, 54.3773),
  ('عجمان', 'امارات', 25.4052, 55.5136),
  ('راس‌الخیمه', 'امارات', 25.7891, 55.9432),
  ('فجیره', 'امارات', 25.1288, 56.3265),
  ('دوحه', 'قطر', 25.2854, 51.531),
  ('کویت', 'کویت', 29.3759, 47.9774),
  ('منامه', 'بحرین', 26.2285, 50.586),
  ('مسقط', 'عمان', 23.588, 58.3829),
  ('صحار', 'عمان', 24.3419, 56.7295),
  ('استانبول', 'ترکیه', 41.0082, 28.9784),
  ('آنکارا', 'ترکیه', 39.9334, 32.8597),
  ('ازمیر', 'ترکیه', 38.4237, 27.1428),
  ('وان', 'ترکیه', 38.5012, 43.3729),
  ('دیاربکر', 'ترکیه', 37.9144, 40.2306),
  ('اربیل', 'عراق', 36.1911, 44.0092),
  ('سلیمانیه', 'عراق', 35.5556, 45.435),
  ('کرکوک', 'عراق', 35.4681, 44.3922),
  ('بغداد', 'عراق', 33.3152, 44.3661),
  ('بصره', 'عراق', 30.5085, 47.7804),
  ('کابل', 'افغانستان', 34.5553, 69.2075),
  ('هرات', 'افغانستان', 34.3529, 62.204),
  ('مزار شریف', 'افغانستان', 36.7069, 67.1122),
  ('کراچی', 'پاکستان', 24.8607, 67.0011),
  ('لاهور', 'پاکستان', 31.5204, 74.3587),
  ('کویته', 'پاکستان', 30.1798, 66.975),
  ('اسلام‌آباد', 'پاکستان', 33.6844, 73.0479),
  ('باکو', 'آذربایجان', 40.4093, 49.8671),
  ('ایروان', 'ارمنستان', 40.1792, 44.4991),
  ('تفلیس', 'گرجستان', 41.7151, 44.8271),
  ('عشق‌آباد', 'ترکمنستان', 37.9601, 58.3261),
  ('دوشنبه', 'تاجیکستان', 38.5598, 68.787),
  ('تاشکند', 'ازبکستان', 41.2995, 69.2401),
];

class ForeignHit {
  final String name, country;
  final double km;
  const ForeignHit(this.name, this.country, this.km);
}

/// The foreign city nearest to a coordinate, or null when there is none
/// within [maxKm] kilometres.
ForeignHit? nearestForeignCity(double lat, double lng, {double maxKm = 150}) {
  ForeignHit? best;
  for (final entry in foreignCities) {
    if ((entry.$3 - lat).abs() > 2 || (entry.$4 - lng).abs() > 2) continue;
    final d = Geo.distanceKm(lat, lng, entry.$3, entry.$4);
    if (d <= maxKm && (best == null || d < best.km)) {
      best = ForeignHit(entry.$1, entry.$2, d);
    }
  }
  return best;
}
