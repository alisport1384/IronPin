import 'market.dart';
import 'product_text.dart';

/// Product-first filtering over actual stored market rows. No values are
/// produced from the calculator's theoretical tables or from a web search.
class SourceCatalog {
  static String _text(Quote q) => ProductText.normalizeLower([
        q.title,
        q.category,
        q.material,
        q.brand,
        q.seller,
        q.loading,
        q.loadingCity,
        q.sellerCity,
        q.terms,
        q.sizeLabel,
        q.thicknessLabel,
        q.dimensionsLabel,
        q.gradeLabel,
        ...q.details.entries.map((e) => '${e.key} ${e.value}'),
      ].join(' '));

  // The input is already lowercase. Only run the chosen family's expression
  // and its exclusions, not all eleven expressions on every row.
  static final _gusset = RegExp(r'لچکی|گوشواره(?:ای)? ورق');
  static final _wallPost = RegExp(r'وال\s*پست|وادار');
  static final _hBeam = RegExp(r'هاش|\bhe[abm]\b|h\s*beam');
  static final _beam =
      RegExp(r'تیر\s*آهن|تیرآهن|\b(?:ipe|ipn|inp|he[abm])\b|beam');
  static final _tee = RegExp(r'سپری|پروفیل\s*t|t\s*bar|t-section');
  static final _patterns = {
    'cut_plate': _gusset,
    'plate': RegExp(r'ورق|پلیت|sheet|plate'),
    'wallpost': _wallPost,
    'stud': RegExp(r'گل\s*میخ|گلمیخ|shear\s*stud'),
    'hbeam': _hBeam,
    'beam': _beam,
    'rebar': RegExp(r'میل\s*گرد|میلگرد|rebar'),
    'channel': RegExp(r'ناودانی|channel|\bup[ne]\b'),
    'angle': RegExp(r'نبشی|angle|\bl\s*section\b'),
    'tee': _tee,
    'rhs': RegExp(r'پروفیل|قوطی|square\s*tube|rectangular\s*tube'),
  };

  static bool matchesProduct(Quote q, String productId) {
    final pattern = _patterns[productId];
    if (pattern == null) return false;
    final title = ProductText.normalizeLower(q.title);
    final titleProducts = _patterns.entries
        .where((entry) => entry.value.hasMatch(title))
        .map((entry) => entry.key)
        .toSet();
    // A specific product in the offer title is stronger evidence than a broad
    // workbook category or seller detail. Do not pull a rebar price into plates
    // merely because a generic feed/category says «ورق», for example.
    if (titleProducts.isNotEmpty && !titleProducts.contains(productId)) {
      return false;
    }
    final text = _text(q);
    if (!pattern.hasMatch(text)) return false;
    return switch (productId) {
      'plate' => !_gusset.hasMatch(text) && !_wallPost.hasMatch(text),
      'hbeam' => _beam.hasMatch(text),
      'beam' => !_hBeam.hasMatch(text),
      'rhs' => !_tee.hasMatch(text),
      _ => true,
    };
  }

  static List<Quote> forProduct(Iterable<Quote> rows, String productId) =>
      rows.where((q) => matchesProduct(q, productId)).toList(growable: false);

  /// Match direct source evidence only. Empty/missing values are not searchable
  /// as if they were present.
  static String evidence(Quote q, List<String> labels,
      {String? fallback, bool titleSearch = false}) {
    for (final entry in q.details.entries) {
      final key = ProductText.normalize(entry.key).toLowerCase();
      if (labels.any((label) => key.contains(label.toLowerCase())) &&
          entry.value.trim().isNotEmpty) {
        return ProductText.normalize(entry.value);
      }
    }
    if (fallback != null && fallback.trim().isNotEmpty) {
      return ProductText.normalize(fallback);
    }
    if (titleSearch) {
      final title = ProductText.normalize(q.title);
      for (final label in labels) {
        final match =
            RegExp('$label\\s*[:：]?\\s*([^،,|؛;]+)', caseSensitive: false)
                .firstMatch(title);
        if (match != null && match[1]!.trim().isNotEmpty) {
          return match[1]!.trim();
        }
      }
    }
    return '';
  }

  static String productType(Quote q, String productId) {
    switch (productId) {
      case 'plate':
      case 'cut_plate':
        return evidence(q, ['نوع ورق', 'نوع', 'جنس']).ifEmpty(() => _firstMatch(
            _text(q),
            r'سیاه|روغنی|گالوانیزه|آجدار|رنگی|اسیدشویی|استیل|ST\s*37|ST\s*52'));
      case 'rebar':
        return evidence(q, ['نوع میلگرد', 'نوع'], fallback: '')
            .ifEmpty(() => _firstMatch(_text(q), r'آجدار|ساده|کلاف'));
      case 'beam':
        return evidence(q, ['نوع تیرآهن', 'استاندارد مقطع', 'استاندارد'],
                fallback: '')
            .ifEmpty(() => _firstMatch(_text(q), r'IPE|IPN|INP'));
      case 'hbeam':
        return evidence(q, ['نوع تیرآهن', 'استاندارد مقطع', 'استاندارد'],
                fallback: '')
            .ifEmpty(() => _firstMatch(_text(q), r'HEA|HEB|HEM|هاش'));
      case 'tee':
        return evidence(q, ['نوع لبه', 'لبه'], fallback: '')
            .ifEmpty(() => _firstMatch(_text(q), r'لبه\s*(?:گرد|تیز)'));
      default:
        return '';
    }
  }

  static String size(Quote q) => q.sizeLabel.isNotEmpty
      ? q.sizeLabel
      : evidence(q, ['سایز', 'قطر', 'ارتفاع اسمی']);

  static String thickness(Quote q) =>
      q.thicknessLabel.isNotEmpty ? q.thicknessLabel : evidence(q, ['ضخامت']);

  static String dimensions(Quote q) => q.dimensionsLabel.isNotEmpty
      ? q.dimensionsLabel
      : evidence(q, ['ابعاد', 'دو بال']);

  static String length(Quote q) {
    if (q.lengthM != null) return '${q.lengthM} متر';
    return evidence(q, ['طول', 'شاخه']);
  }

  static String weight(Quote q) {
    if (q.pieceKg != null) return '${q.pieceKg} کیلوگرم';
    if (q.kgm != null) return '${q.kgm} کیلوگرم/متر';
    return evidence(q, ['وزن', 'جرم']);
  }

  static String web(Quote q) => evidence(q, ['جان', 'عرض جان']);
  static String flange(Quote q) => evidence(q, ['بال', 'عرض بال']);

  static String _firstMatch(String text, String pattern) =>
      RegExp(pattern, caseSensitive: false).firstMatch(text)?[0] ?? '';
}

extension _IfEmpty on String {
  String ifEmpty(String Function() fallback) => isEmpty ? fallback() : this;
}
