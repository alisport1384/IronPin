import 'market.dart';
import 'product_text.dart';
import 'source_catalog.dart';

/// Share a small time budget between indexing, searching and building a picker.
/// Yield to the event queue (not just microtasks) and check for a newer request
/// before touching the iterator again. No isolate copy of the archive.
Future<bool> visitSourceItems<T>(Iterable<T> items, void Function(T) visit,
    bool Function() cancelled) async {
  if (cancelled()) return false;
  final watch = Stopwatch()..start();
  var count = 0;
  for (final item in items) {
    visit(item);
    if (++count < 512 && watch.elapsedMicroseconds < 3000) continue;
    await Future<void>.delayed(Duration.zero);
    if (cancelled()) return false;
    count = 0;
    watch.reset();
  }
  return !cancelled();
}

/// A single product and a single published snapshot at a time. The lists hold
/// references, not decoded copies or precomputed search text for every quote.
Future<Map<String, List<Quote>>?> indexSources(
    List<Quote> snapshot, String product, bool Function() cancelled) async {
  final groups = <String, List<Quote>>{};
  final done = await visitSourceItems(snapshot, (q) {
    // The Sources tab is a price browser, not a catalog of unverifiable leads.
    // Require a real positive amount (or a valid text-extracted amount) before
    // product classification can add a row to the visible index.
    final hasPriceAndMeasure = q.isEligibleOffer;
    if (hasPriceAndMeasure && SourceCatalog.matchesProduct(q, product)) {
      (groups[q.endpoint] ??= []).add(q);
    }
  }, cancelled);
  return done ? groups : null;
}

enum SourceField {
  factory('برند / کارخانه طبق منبع'),
  location('محل ثبت‌شده'),
  city('شهر'),
  title('نام محصول طبق منبع');

  const SourceField(this.label);
  final String label;

  static String _known(String value) {
    final normalized = ProductText.normalize(value);
    return const {'', 'نامشخص', 'نامعلوم', 'unknown', '-'}
            .contains(normalized.toLowerCase())
        ? ''
        : normalized;
  }

  String read(Quote q) {
    switch (this) {
      case SourceField.title:
        return q.title;
      case SourceField.factory:
        return _known(SourceCatalog.evidence(
            q, const ['کارخانه', 'تولیدکننده', 'برند', 'نام کارخانه'],
            fallback: q.brand));
      case SourceField.location:
        final direct = SourceCatalog.evidence(
            q, const ['محل تولید', 'محل بارگیری', 'بارگیری', 'محل تحویل']);
        if (direct.isNotEmpty) return _known(direct);
        for (final value in [q.loadingCity, q.loading, q.sellerCity]) {
          final known = _known(value);
          if (known.isNotEmpty) return known;
        }
        return '';
      case SourceField.city:
        // This filter means the seller/source city, not the delivery or
        // loading destination. Prefer the structured seller city even if
        // arbitrary source details mention another city (e.g. a producer city).
        final sellerCity = _known(q.sellerCity);
        if (sellerCity.isNotEmpty) return sellerCity;
        // Do not use SourceCatalog.evidence's broad `contains` matching here:
        // a key such as «شهر بارگیری» also matches generic «شهر» and used to
        // confuse a seller's city with its dispatch location.
        for (final entry in q.details.entries) {
          final key = ProductText.normalize(entry.key).toLowerCase();
          final isDispatchLocation = const [
            'بارگیری',
            'تحویل',
            'ارسال',
            'محل تولید',
            'محل بار',
          ].any(key.contains);
          if (isDispatchLocation) continue;
          final isSellerCity = const [
                'شهر فروشنده',
                'شهر دفتر',
                'شهر شرکت',
                'شهرستان',
                'استان',
              ].any(key.contains) ||
              key == 'شهر';
          if (isSellerCity && entry.value.trim().isNotEmpty) {
            final known = _known(entry.value);
            if (known.isNotEmpty) return known;
          }
        }
        // Loading city is intentionally excluded; it belongs to
        // SourceField.location. Unknown seller cities stay unknown.
        return '';
    }
  }
}

/// Only called for the chosen endpoint. Preserve source order, null prices and
/// the original search coverage (including arbitrary source-specific details).
Future<List<Quote>?> filterSourceRows(
    List<Quote> rows,
    Map<SourceField, String> fields,
    String query,
    bool Function() cancelled) async {
  final needle = ProductText.normalizeLower(query);
  if (needle.isEmpty && fields.isEmpty) return rows;
  final hits = <Quote>[];
  final done = await visitSourceItems(rows, (q) {
    for (final field in fields.entries) {
      if (ProductText.normalizeLower(field.key.read(q)) !=
          ProductText.normalizeLower(field.value)) return;
    }
    if (needle.isEmpty ||
        ProductText.normalizeLower(q.title).contains(needle) ||
        ProductText.normalizeLower([
          q.title,
          q.category,
          q.productSearchText,
          q.brand,
          q.seller,
          q.loading,
          q.loadingCity,
          q.sellerCity,
          ...q.details.entries.map((e) => '${e.key} ${e.value}'),
        ].join(' '))
            .contains(needle)) {
      hits.add(q);
    }
  }, cancelled);
  return done ? hits : null;
}
