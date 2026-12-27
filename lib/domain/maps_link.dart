import 'abroad_places.dart';
import 'geo_city.dart';
import 'market.dart' show latin;
import 'phone_city.dart' show cityLatinNames, knownCities;

/// A Google Maps reference found in a post or in an image.
///
/// The app has no geocoder and no network call of its own, so a link is read the
/// way the sender wrote it:
///
///  * a long link carries the coordinates (`@35.27,59.21`, `!3d!4d`, `?q=`,
///    `?ll=`) or a place name (`/place/Kaveh+Steel/`), and both are facts;
///  * a short link (`maps.app.goo.gl/…`) carries nothing, so it is stored as
///    «لینک کوتاه؛ بدون مختصات» and never guessed;
///  * coordinates outside Iran's bounding box are refused, because a marker
///    dropped in another country is a bad paste, not a location.
class MapsInfo {
  final String url;

  /// `مختصات`, `نام مکان`, `لینک کوتاه` or `نامعتبر`.
  final String kind;
  final double? lat, lng;
  final String placeName;

  /// City read out of the place name or the link's address text.
  final String city;
  final bool inIran;

  /// Province of the coordinates (or of the named city), `''` when unknown.
  final String province;

  /// Country of a pin that resolved outside Iran (`امارات`…), `''` otherwise.
  /// A pin in Iran, or a bare place name, carries none — the app reads
  /// Iranian prices, so «بیرون از ایران» is always stated, never guessed.
  final String country;

  /// How [city] was reached: `نام مکان` (written in the link) or `مختصات`
  /// (the coordinates fall in, or nearest to, that city).
  final String cityBasis;

  /// Distance from the coordinates to the centre of [city], when the city was
  /// taken from the coordinates.
  final double? cityKm;

  const MapsInfo({
    required this.url,
    required this.kind,
    this.lat,
    this.lng,
    this.placeName = '',
    this.city = '',
    this.inIran = false,
    this.province = '',
    this.cityBasis = '',
    this.cityKm,
    this.country = '',
  });

  /// True for every pin we actually read, in Iran or not — a foreign pin is
  /// a fact, not a mistake. [inIran] says which side of the border it is.
  bool get hasCoordinates => lat != null && lng != null && (inIran || country.isNotEmpty);
  bool get hasCity => city.isNotEmpty;

  String get coordinates => hasCoordinates
      ? '${lat!.toStringAsFixed(5)},${lng!.toStringAsFixed(5)}'
      : '';

  String get evidence {
    final parts = <String>[
      if (hasCoordinates) 'مختصات $coordinates',
      if (placeName.isNotEmpty) 'مکان «$placeName»',
      if (city.isNotEmpty)
        cityBasis == 'مختصات'
            ? 'شهر $city${province.isEmpty ? '' : '، استان $province'} '
                '(از مختصات${cityKm == null ? '' : '، ${cityKm!.round()} کیلومتر تا مرکز شهر'})'
            : 'شهر $city${province.isEmpty ? '' : '، استان $province'}',
      if (!hasCoordinates && placeName.isEmpty)
        kind == 'لینک کوتاه'
            ? 'لینک کوتاه؛ مختصات داخل آدرس نیست و بازکردن آن نیازمند اینترنت است'
            : 'آدرس بدون مختصات',
      if (country.isNotEmpty) 'بیرون از ایران ($country)',
      if (country.isEmpty && lat != null && lng != null && !inIran)
        'مختصات بیرون از ایران؛ رد شد',
    ];
    return parts.join(' • ');
  }
}

final RegExp mapsUrlPattern = RegExp(
    r'(?:https?://)?(?:www\.)?(?:google\.[a-z.]{2,7}/maps[^\s<>"\]\)]*|maps\.google\.[a-z.]{2,7}[^\s<>"\]\)]*|maps\.app\.goo\.gl/[^\s<>"\]\)]*|goo\.gl/maps/[^\s<>"\]\)]*|g\.co/maps/[^\s<>"\]\)]*|nshn\.ir/[^\s<>"\]\)]*|neshan\.org/maps[^\s<>"\]\)]*|balad\.ir/[^\s<>"\]\)]*|waze\.com/(?:[a-z\-]+/)?(?:ul|live-map)[^\s<>"\]\)]*)',
    caseSensitive: false);

bool isMapsUrl(String value) => mapsUrlPattern.hasMatch(latin(value));

/// A link whose coordinates live behind a redirect (`maps.app.goo.gl/…`).
bool isShortMapsUrl(String value) {
  final v = latin(value).toLowerCase();
  if (v.contains('maps.app.goo.gl') ||
      v.contains('goo.gl/maps') ||
      v.contains('g.co/maps')) {
    return true;
  }
  // Neshan and Balad share codes (`nshn.ir/abc123`, `balad.ir/p/…`) carry no
  // coordinates of their own; the ones that do are ordinary long links.
  final hasPoint = RegExp(r'[?&#](?:lat|latitude|ll|origin|destination)=|/@-?\d')
      .hasMatch(v);
  if (hasPoint) return false;
  return RegExp(r'nshn\.ir/[a-z0-9_\-]{4,}').hasMatch(v) ||
      RegExp(r'balad\.ir/p/').hasMatch(v) ||
      v.contains('neshan.org/maps/share');
}

/// Short links of a text, de-duplicated, in the order they were written.
List<String> shortMapsLinksIn(String text) {
  final out = <String>[];
  for (final m in mapsUrlPattern.allMatches(latin(text))) {
    var url = m[0]!;
    if (!url.startsWith('http')) url = 'https://$url';
    if (isShortMapsUrl(url) && !out.contains(url)) out.add(url);
  }
  return out;
}

/// Every maps link of a text, with what can be read from it offline.
List<MapsInfo> mapsLinksIn(String text) {
  final out = <MapsInfo>[];
  final seen = <String>{};
  for (final m in mapsUrlPattern.allMatches(latin(text))) {
    var url = m[0]!;
    if (!url.startsWith('http')) url = 'https://$url';
    if (!seen.add(url)) continue;
    out.add(parseMapsUrl(url));
  }
  return out;
}

/// Parses one Maps URL. Pure, no network.
MapsInfo parseMapsUrl(String raw) {
  var url = latin(raw).trim();
  if (!url.startsWith('http')) url = 'https://$url';
  final lower = url.toLowerCase();
  final shortLink = isShortMapsUrl(lower);

  double? lat, lng;
  void take(RegExp re) {
    if (lat != null) return;
    final m = re.firstMatch(url);
    final a = m == null ? null : double.tryParse(m[1] ?? '');
    final b = m == null ? null : double.tryParse(m[2] ?? '');
    if (a == null || b == null) return;
    if (a.abs() > 90 || b.abs() > 180) return;
    lat = a;
    lng = b;
  }

  // Long URL shapes, most specific first.
  take(RegExp(r'!3d(-?\d{1,3}\.\d+)!4d(-?\d{1,3}\.\d+)'));
  take(RegExp(r'[?&](?:q|query|ll|center|destination|daddr)=(-?\d{1,3}\.\d+)(?:\s|\+|%20)*,(?:\s|\+|%20)*(-?\d{1,3}\.\d+)'));
  // Neshan (`?lat=…&lng=…`) and Balad (`?latitude=…&longitude=…`).
  take(RegExp(r'[?&]lat(?:itude)?=(-?\d{1,3}\.\d+)&(?:amp;)?(?:lng|lon|longitude)=(-?\d{1,3}\.\d+)'));
  take(RegExp(r'[?&](?:destination|origin)=(-?\d{1,3}\.\d+)\s*(?:,|%2C)\s*(-?\d{1,3}\.\d+)', caseSensitive: false));
  take(RegExp(r'[?&](?:q|query|ll|center)=(-?\d{1,3}\.\d+)%2C(-?\d{1,3}\.\d+)', caseSensitive: false));
  take(RegExp(r'@(-?\d{1,3}\.\d+),(-?\d{1,3}\.\d+)'));
  take(RegExp(r'/(-?\d{1,3}\.\d+),(?:\+|%20)*(-?\d{1,3}\.\d+)'));

  var place = '';
  final placeMatch = RegExp(r'/place/([^/@?]+)').firstMatch(url);
  if (placeMatch != null) {
    place = _cleanPlace(placeMatch[1]!);
  } else {
    final q = RegExp(r'[?&](?:q|query)=([^&]+)').firstMatch(url);
    if (q != null) {
      final value = _decode(q[1]!.replaceAll('+', ' '));
      if (!RegExp(r'^-?\d{1,3}\.\d+\s*,\s*-?\d{1,3}\.\d+$').hasMatch(value)) {
        place = _cleanPlace(value);
      }
    }
    if (place.isEmpty) {
      final dir = RegExp(r'/dir/([^/@?]+)').firstMatch(url);
      if (dir != null) place = _cleanPlace(dir[1]!);
    }
  }

  // A pin inside Iran's bounding box can still be دبی: the box covers the
  // whole Gulf coast. The side of the border is decided by which city —
  // Iranian or foreign — is nearer to the pin, never by the box alone.
  final inBox = lat != null &&
      lng != null &&
      lat! >= 24.5 &&
      lat! <= 40.0 &&
      lng! >= 43.5 &&
      lng! <= 63.5;
  final iranHit = inBox ? Geo.nearest(lat!, lng!) : null;
  final foreignHit =
      lat != null && lng != null ? nearestForeignCity(lat!, lng!) : null;
  // Closer to a foreign city than to any Iranian one → the pin is not in
  // Iran, even though Iran's bounding box covers the whole Gulf coast.
  final foreignWins =
      foreignHit != null && (iranHit == null || foreignHit.km < iranHit.km);
  final inIran = inBox && !foreignWins;

  // A city named inside the place name or the query is written evidence.
  final named = cityInText('$place ${_decode(url)}');
  // Coordinates answer with the city they fall in; a place name the seller
  // typed is still the stronger statement and is kept when both exist.
  final hit = inIran ? Geo.nearest(lat!, lng!) : null;
  final city = named.isNotEmpty
      ? named
      : (hit?.city.name ?? (foreignWins ? foreignHit.name : ''));
  final province = hit?.city.province ??
      (named.isEmpty ? '' : Geo.provinceOf(named));
  final country =
      named.isEmpty && foreignWins ? foreignHit.country : '';

  final kind = (lat != null && lng != null)
      ? 'مختصات'
      : shortLink
          ? 'لینک کوتاه'
          : place.isNotEmpty
              ? 'نام مکان'
              : 'نامعتبر';
  return MapsInfo(
      url: url,
      kind: kind,
      lat: lat,
      lng: lng,
      placeName: place,
      city: city,
      inIran: inIran,
      province: province,
      cityBasis: city.isEmpty
          ? ''
          : named.isNotEmpty
              ? 'نام مکان'
              : 'مختصات',
      cityKm: named.isEmpty ? (hit?.km ?? foreignHit?.km) : null,
      country: country);
}

String _decode(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    // A raw Persian place name is legal in a URL but not valid percent
    // encoding; the text itself is what the seller wrote, so keep it.
    return value;
  }
}

String _cleanPlace(String value) {
  var s = _decode(value.replaceAll('+', ' '));
  // Direction marks that maps pages wrap names in are not part of the name.
  s = s.replaceAll(RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > 90 ? s.substring(0, 90) : s;
}

/// One alternation over every known city name, longest first, compiled once.
///
/// This ran once per stored row with a fresh `RegExp` per city (hundreds of
/// compilations per row); on a large refresh that alone kept the interface
/// busy for seconds.
final Map<String, String> _cityByKey = () {
  final out = <String, String>{};
  for (final city in knownCities) {
    out[Geo.key(latin(city))] = city;
  }
  for (final c in Geo.cities) {
    // Short or common-word names («بم» is listed above on purpose) are only
    // accepted from the curated list; the gazetteer adds real city names.
    if (c.population < 20000 || c.name.length < 4) continue;
    out.putIfAbsent(Geo.key(latin(c.name)), () => c.name);
  }
  return out;
}();

final RegExp _cityPattern = () {
  final names = <String>{};
  for (final city in [...knownCities, ..._cityByKey.values]) {
    names.add(latin(city));
  }
  final ordered = names.toList()..sort((a, b) => b.length.compareTo(a.length));
  // A half-space, a space or nothing between the parts is the same name.
  final body = ordered
      .map((n) => n
          .split(RegExp('[\u200c\\s]+'))
          .map(RegExp.escape)
          .join('[\u200c\\s]?'))
      .join('|');
  return RegExp('(?<![\\p{L}])(?:$body)(?![\\p{L}])', unicode: true);
}();

final RegExp _latinCityPattern = () {
  final ordered = cityLatinNames.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  return RegExp('(?<![a-z])(?:${ordered.map(RegExp.escape).join('|')})(?![a-z])');
}();

/// Words that look like a city but are a product, a brand or a mill in a steel
/// price list («میلگرد نیشابور» is a mill, not the seller's office).
final RegExp _millContext = RegExp(
    r'(?:میلگرد|تیرآهن|نبشی|ناودانی|ورق|فولاد|ذوب\s*آهن|نورد|کارخانه|برند|تولیدی|محصول)\s*$');

/// First known city named in a text, or `''`.
String cityInText(String text) {
  final t = latin(text);
  String best = '';
  for (final m in _cityPattern.allMatches(t)) {
    final hit = m[0]!;
    if (hit.length > best.length) best = hit;
  }
  if (best.isEmpty) {
    final m = _latinCityPattern.firstMatch(t.toLowerCase());
    return m == null ? '' : (cityLatinNames[m[0]!] ?? '');
  }
  return _cityByKey[Geo.key(best)] ?? '';
}

/// Every known city named in a text, in the order written, without the ones
/// that directly follow a product or mill word.
List<String> citiesInText(String text) {
  final t = latin(text);
  final out = <String>[];
  for (final m in _cityPattern.allMatches(t)) {
    final before = t.substring(m.start > 24 ? m.start - 24 : 0, m.start);
    if (_millContext.hasMatch(before)) continue;
    final city = _cityByKey[Geo.key(m[0]!)];
    if (city != null && !out.contains(city)) out.add(city);
  }
  return out;
}

/// «آدرس/نشانی» introduce an address by themselves; the weaker words (دفتر،
/// انبار، محل بارگیری …) only when the seller put a colon after them, so
/// «کارخانه ذوب‌آهن اصفهان» in a price row is never read as the seller's address.
final RegExp _addressLine = RegExp(
    r'(?:آدرس|ادرس|نشانی)(?:\s+(?:دفتر|انبار|کارخانه|فروشگاه|ما))?\s*[:：\-]?\s*([^\n]{4,160})');
final RegExp _weakAddressLine = RegExp(
    r'(?:دفتر(?:\s+(?:مرکزی|فروش))?|انبار|محل\s+بارگیری|موقعیت|کارگاه|فروشگاه)\s*[:：]\s*([^\n]{4,160})');

/// Written address of a post, or `''`.
String addressIn(String text) {
  final t = latin(text);
  final m = _addressLine.firstMatch(t) ?? _weakAddressLine.firstMatch(t);
  if (m == null) return '';
  return m[1]!.trim();
}

/// Evidence lines for every maps link of a text.
Map<String, String> mapsEvidence(String text) {
  final links = mapsLinksIn(text);
  if (links.isEmpty) return const {};
  final out = <String, String>{};
  for (var i = 0; i < links.length && i < 3; i++) {
    out['نقشه ${i + 1}'] = links[i].evidence;
  }
  final withCity = links.firstWhere((l) => l.hasCity, orElse: () => links.first);
  if (withCity.hasCity) {
    out['مبنای شهر از نقشه'] = withCity.cityBasis == 'مختصات'
        ? '${withCity.city} (از مختصات)'
        : withCity.city;
  }
  return out;
}

/* ------------------------------------------------- presence (P1 port) --- */

/// Words that say the seller *is here*: an office, a warehouse, a shop, a
/// branch, a loading place. «ارسال به تهران» is a destination, «دفتر در
/// تهران» is presence, so the destination words are deliberately not in this
/// list.
final RegExp _presenceWords = RegExp(
    r'(?:دفتر|انبار|فروشگاه|نمایندگی|شعبه|کارگاه|محل\s*بارگیری|مستقر|حضور|در\s+خدمت|ما\s+در|فروشنده|توزیع|پخش|انبارمان|دفترمان)');

/// «ارسال به مشهد» / «تحویل در تبریز»: a destination, never the seller's place.
final RegExp _destinationBefore = RegExp(
    r'(?:ارسال|تحویل|حمل|صادرات|فرستادن|پست)\s+(?:به|در|تا)\s*$');

/// City named by a sentence about the seller's own presence, without a
/// written address label («فروشنده میلگرد در مشهد موجود است»، «انبار ما در
/// بناب»).
///
/// This is the one rung the app was missing between the landline ladder and
/// the abroad rung. The guard is the app's own adjacency rule (a product word
/// directly before the city), not the full mill-brand machinery, which stays
/// on the server — a presence sentence is only trusted when one of the
/// presence words sits in the same breath as the city.
({String city, String province, String mention})? presencePlace(String text) {
  final t = latin(text);
  if (t.isEmpty) return null;
  for (final m in _cityPattern.allMatches(t)) {
    final hit = m[0]!;
    final before = t.substring(m.start - 60 < 0 ? 0 : m.start - 60, m.start);
    final after = t.substring(m.end, (m.end + 40).clamp(0, t.length));
    if (_millContext.hasMatch(before)) continue;
    if (_destinationBefore.hasMatch(before)) continue;
    if (!_presenceWords.hasMatch(before) && !_presenceWords.hasMatch(after)) {
      continue;
    }
    final city = _cityByKey[Geo.key(hit)];
    if (city == null) continue;
    return (city: city, province: Geo.provinceOf(city), mention: hit.trim());
  }
  // A Latin-spelled city enjoys the same rule.
  final lower = t.toLowerCase();
  for (final m in _latinCityPattern.allMatches(lower)) {
    final before = lower.substring(m.start - 60 < 0 ? 0 : m.start - 60, m.start);
    final after = lower.substring(m.end, (m.end + 40).clamp(0, lower.length));
    if (_destinationBefore.hasMatch(before)) continue;
    if (!_presenceWords.hasMatch(before) && !_presenceWords.hasMatch(after)) {
      continue;
    }
    final city = cityLatinNames[m[0]!] ?? '';
    if (city.isEmpty) continue;
    return (city: city, province: Geo.provinceOf(city), mention: m[0]!);
  }
  return null;
}

/* ------------------------------------------------------------ url rung --- */

/// Well-known platform prefixes that introduce a handle («instagram:…»).
final RegExp _keyPrefix = RegExp(
    r'^(?:site|instagram|telegram|t\.me|eitaa|whatsapp|soroush|igap|gap|rubika|bale|aparat|youtube|linkedin|facebook):',
    caseSensitive: false);

/// A slug that is about a mill, a product or a price list, not about the
/// seller's office.
final RegExp _millSlug = RegExp(
    r'^(?:foulad|foolad|ahan|steel|rebar|girder|sheet|mill|factory|price|prices|ferro|navdani|nabshi|forosh|shop|product|products)$',
    caseSensitive: false);
final RegExp _millWordFa = RegExp(
    r'^(?:کارخانه|کارخانجات|قیمت|قیمتها|میلگرد|تیرآهن|نبشی|ناودانی|ورق|فولاد|محصول|محصولات|فروشگاه|نورد|ذوب)$');

/// City named by the address of a source itself — a page path, a domain
/// label or a social handle («instagram:ahanalat.shiraz», «assen.ir/factory/…»).
///
/// This is the weakest rung of the ladder: the seller types their own handle,
/// so a city in it is a statement about themselves. A product path is not:
/// «…/قیمت-میلگرد-نیشابور» is a mill, and a mill slug ends the reading.
String cityInUrl(Iterable<String> parts) {
  final raw = parts
      .where((p) => p.trim().isNotEmpty)
      .join(' ')
      .replaceAll(RegExp(r'https?://', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'www\.', caseSensitive: false), ' ')
      .replaceAll(_keyPrefix, ' ');
  if (raw.isEmpty) return '';

  final tokens = raw
      .split(RegExp(r'[\s/?#&=,+;:]+'))
      .where((token) => token.isNotEmpty);
  var afterMill = false;
  for (final token in tokens) {
    var text = token;
    try {
      text = Uri.decodeComponent(token);
    } catch (_) {
      text = token;
    }
    final slugs = text
        .split(RegExp(r'[-_.]+'))
        .where((slug) => slug.isNotEmpty)
        .toList();
    final firstIsMill = slugs.isNotEmpty &&
        (_millSlug.hasMatch(slugs.first) || _millWordFa.hasMatch(slugs.first));
    if (afterMill || firstIsMill) {
      afterMill = true;
      continue;
    }
    afterMill = slugs.any((slug) =>
        _millSlug.hasMatch(slug) || _millWordFa.hasMatch(slug));

    final city = cityInText(text);
    if (city.isEmpty) continue;
    // «قیمت-میلگرد-نیشابور»: the mill guard works on the separators too.
    final spaced = latin(text).replaceAll(RegExp(r'[-_.]+'), ' ');
    final m = _cityPattern.firstMatch(spaced);
    if (m != null) {
      final before = spaced.substring(
          m.start - 24 < 0 ? 0 : m.start - 24, m.start);
      if (before.isNotEmpty && _millContext.hasMatch(before)) continue;
    }
    return city;
  }
  return '';
}
