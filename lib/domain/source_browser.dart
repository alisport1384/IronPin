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
    final hasPrice =
        (q.amount != null && q.amount!.isFinite && q.amount! > 0) ||
            (q.taxPairBaseTextAmount != null && q.taxPairBaseTextAmount! > 0) ||
            q.hasUsableTextAmount;
    if (hasPrice && SourceCatalog.matchesProduct(q, product)) {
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
        final direct = SourceCatalog.evidence(q, const [
          'شهر بارگیری',
          'شهر محل تحویل',
          'شهر فروشنده',
          'شهرستان',
          'استان',
          'شهر'
        ]);
        if (direct.isNotEmpty) return _known(direct);
        for (final value in [q.loadingCity, q.sellerCity]) {
          final known = _known(value);
          if (known.isNotEmpty) return known;
        }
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
