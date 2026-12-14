import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import '../domain/market.dart';
import '../domain/text_engine.dart';
import '../domain/product_text.dart';

/// Header-driven tables, not a guessed endpoint or platform-specific JSON API.
/// Only explicit table/cell currency is authoritative; page receipt is not rate time.
class PublicTables {
  static final _priceColumn = RegExp(r'^قیمت(?:\s|\(|$)');
  // A column that describes the thing sold. A date column alone does not: a
  // table of dates and prices is the history of one price, not a price list.
  static final _attributeColumn = RegExp(
      'سایز|ضخامت|برند|کارخانه|تولید کننده|استاندارد|آنالیز|محل تحویل|بارگیری|واحد|حالت|وزن|نام|محصول|کالا|شرح|ابعاد|طول|عرض|گرید');
  static final _statisticColumn =
      RegExp(r'^(?:میانگین|میانه|کمترین|بیشترین|بازه)(?:\s|$)');
  static final _nameLabel = RegExp(r'^\s*نام\s*(?:کالا|محصول)\s*[:：]\s*');

  // A title that announces figures about prices rather than prices on offer.
  static final _statisticTitle =
      RegExp('میانه|میانگین|نمودار|روند|مقایسه|تاریخچه|پیش‌بینی|پیش بینی');

  static String _cellText(Element cell, {bool skipDiffTags = false}) {
    final sb = StringBuffer();
    void walk(Node n) {
      if (n is Text) {
        final t = n.text;
        if (t.trim().isEmpty) {
          if (sb.isNotEmpty && !sb.toString().endsWith(' ')) sb.write(' ');
          return;
        }
        sb.write(t);
        return;
      }
      if (n is Element) {
        if (skipDiffTags) {
          final cls = (n.attributes['class'] ?? '').toLowerCase();
          if (RegExp(
                  r'\b(?:change|diff|delta|fluctuation|trend|percent|stat)\b')
              .hasMatch(cls)) {
            return;
          }
          final pure = latin(n.text).trim();
          if (pure == 'ثابت' || pure == '-') return;
        }
        if (n.localName == 'br') {
          if (sb.isNotEmpty && !sb.toString().endsWith(' ')) sb.write(' ');
          return;
        }
        final isSep = const {
          'div',
          'p',
          'li',
          'span',
          'small',
          'time',
          'a',
          'h1',
          'h2',
          'h3',
          'h4',
        }.contains(n.localName);
        if (isSep && sb.isNotEmpty && !sb.toString().endsWith(' ')) {
          sb.write(' ');
        }
        for (final c in n.nodes) {
          walk(c);
        }
        if (isSep && sb.isNotEmpty && !sb.toString().endsWith(' ')) {
          sb.write(' ');
        }
      }
    }

    walk(cell);
    // Separate adjacent Latin/Persian digits or glued thousands groups like "1,579,500۱٬۷۳۷٬۰۰۰".
    var out = sb.toString().replaceAllMapped(
        RegExp(r'([0-9])([۰-۹٠-٩])|([۰-۹٠-٩])([0-9])'),
        (m) => '${m[1] ?? m[3]} ${m[2] ?? m[4]}');
    out = latin(out);
    out = out.replaceAllMapped(
        RegExp(r'(\d{1,3}(?:,\d{3})+)(?=\d)'), (m) => '${m[1]} ');
    return out;
  }

  static final _rowSpecsNoise = RegExp(
      r'محل\s*بارگیری\s*[:：]|واحد\s*فروش\s*[:：]|ضخامت\s*[:：]|سایز\s*چشمه(?:\s*توری)?\s*[:：]|وزن\s*تقریبی\s*[:：]');

  static bool _isValidHeaderRow(List<Element> cells, List<String> text) {
    if (text.length < 2) return false;
    if (text.any((s) => s.length > 55 || _rowSpecsNoise.hasMatch(s))) {
      return false;
    }
    if (cells.any((c) => c
        .querySelectorAll('a')
        .any((a) => ProductText.category(a.text).isNotEmpty))) {
      return false;
    }
    return true;
  }

  static ({String chosenText, String unit, String approxNote})?
      _resolveApproxPrice(String priceForMoney, String columnUnit) {
    if (!RegExp(r'[≈~]|معادل').hasMatch(priceForMoney)) return null;
    final parts = priceForMoney
        .split(RegExp(r'\s*(?:≈|~|معادل)\s*'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length < 2) return null;
    String? matched;
    String matchedUnit = columnUnit;
    if (columnUnit != 'unknown') {
      for (final p in parts) {
        if (TextPriceEngine.priceUnit(p) == columnUnit) {
          matched = p;
          break;
        }
      }
    }
    if (matched == null) {
      for (final p in parts) {
        final u = TextPriceEngine.priceUnit(p);
        final hasMoney = RegExp(r'\d').hasMatch(p);
        if (hasMoney && u != 'unknown') {
          matched = p;
          if (columnUnit == 'unknown') matchedUnit = u;
          break;
        }
      }
    }
    matched ??= parts.first;
    return (
      chosenText: matched,
      unit: matchedUnit,
      approxNote: priceForMoney,
    );
  }

  static bool _hasTaxRatio(List<double> values) {
    if (values.length != 2) return false;
    final lo = values[0] < values[1] ? values[0] : values[1];
    final hi = values[0] < values[1] ? values[1] : values[0];
    if (lo <= 0) return false;
    final ratio = hi / lo;
    return ratio >= 1.088 && ratio <= 1.106;
  }

  static final _inlineDatePattern = RegExp(
    r'(?:(?:آخرین\s*)?(?:به‌روزرسانی|به\s*روز\s*رسانی|بروزرسانی|تاریخ)\s*[:：]?\s*)?'
    r'(?:(?:1[34]\d{2})[/.\-]\d{1,2}[/.\-]\d{1,2}(?:\s+(?:ساعت\s*)?\d{1,2}:\d{2})?|'
    r'\d{1,2}\s+(?:فروردین|اردیبهشت|خرداد|تیر|مرداد|شهریور|مهر|آبان|آذر|دی|بهمن|اسفند)\s+(?:ماه\s+)?1[34]\d{2}|'
    r'20\d{2}-\d{2}-\d{2}(?:T[^\s]+)?)',
  );

  static final _rowPieceKgPattern = RegExp(
    r'وزن\s*[:：]?\s*(\d+(?:[.,٫]\d+)?)\s*(?:کیلوگرم|کیلو)(?!\s*(?:بر|در|/)\s*متر)',
  );

  static double? _explicitPieceKg(String title) {
    for (final m in _rowPieceKgPattern.allMatches(title)) {
      final prefix = title.substring(0, m.start).trimRight();
      if (RegExp(r'(?:هر|در)\s*متر$').hasMatch(prefix)) continue;
      final v = number(m[1]!);
      if (v != null && v > 0) return v;
    }
    return null;
  }

  /// The product a heading or a table caption names, without the words around
  /// it: «قیمت میلگرد ۸» → «میلگرد 8», «قیمت تیرآهن ۱۴ به تفکیک کارخانه» →
  /// «تیرآهن 14». Empty when the text names no product of the vocabulary or is
  /// a sentence rather than a title.
  static String ownerPhrase(String heading) {
    final parts = latin(heading)
        .split(RegExp(r'[|·•:؛(\[+]| - | – '))
        .map((p) => p.trim())
        .where((p) => ProductText.category(p).isNotEmpty);
    if (parts.isEmpty) return '';
    final phrase = parts.first
        .replaceFirst(
            RegExp(
                r'^(?:(?:جدول|لیست|آخرین)\s+)?قیمت\s+(?:(?:روز|امروز|خرید|فروش)\s+)?'),
            '')
        .replaceFirst(
            RegExp(
                r'\s+(?:امروز|به تفکیک|در بازار|بازار|همه|تمام|کلیه)(?:\s.*)?$'),
            '')
        .trim();
    // A title names its product first («میلگرد 8», «ورق سیاه»). A phrase
    // that only mentions one («روند تغییرات قیمت پروفیل») is about something
    // else — a trend, a comparison — and owns no rows.
    return phrase.length > 48 ||
            ProductText.product.matchAsPrefix(ProductText.normalize(phrase)) ==
                null
        ? ''
        : phrase;
  }

  /// [headingOwned] is the reading for a seller's website nobody wrote an
  /// adapter for. Such pages rarely repeat the product in every row: the
  /// heading above the table (or its caption) says what the table lists, the
  /// header says which column is the price, and the rows carry size, brand and
  /// amount. In this mode
  ///
  /// * a header is a first/`thead`/all-`th` row with a «قیمت» column and at
  ///   least one describing column; a table of averages and ranges is not a
  ///   price list and is left alone;
  /// * a row may name its product itself, in a hidden «نام کالا : …» cell, or
  ///   inherit it from the table's caption or the nearest title before the
  ///   table (a heading, or the `<header>` of its section) — written by the
  ///   source in each case, and recorded as the basis; a title that announces
  ///   a median, a chart or a comparison owns nothing;
  /// * a one-cell row with a date («آخرین بروز رسانی : …») dates the table, and
  ///   a unit written in the price header («قیمت (تومان/کیلو)») is the unit;
  /// * when one heading owns several tables whose rows cannot be told apart
  ///   (no brand, no product in the row), none of them is read: their
  ///   difference is somewhere this reader cannot see.
  ///
  /// Nothing else changes: currency still comes only from the header or the
  /// cell, an amount without it stays a text amount, and a date is never taken
  /// from the time of reading.
  static List<Quote> read(
      {required String body,
      required String url,
      required String endpoint,
      required String seller,
      required String city,
      required String category,
      required DateTime fetchedAt,
      bool inlinePriceUnits = false,
      bool headingOwned = false,
      String productHint = ''}) {
    final doc = html.parse(body), out = <Quote>[];
    DateTime? precedingDate;
    String rawDate = '', sheetKind = '';
    String precedingTax = 'نامشخص';
    var tableIndex = 0;
    final seen = <String, int>{};
    // Heading-owned reading: the product phrase of the nearest heading that
    // names one, and the tables that depend on it alone.
    var owner = '';
    final owned = <String, List<List<Quote>>>{};
    void table(Element table) {
      final rows = table.querySelectorAll('tr');
      List<String>? headers;
      final caption = headingOwned
          ? ownerPhrase(table.querySelector('caption')?.text ?? '')
          : '';
      // Of a caption and the heading before the table, the one that says
      // more: «تیرآهن 14» rather than «تیرآهن».
      final tableOwner =
          caption.isEmpty || owner.contains(caption) ? owner : caption;
      DateTime? tableDate;
      var tableDateRaw = '';
      if (headingOwned) {
        for (final row in rows) {
          final only = row.children
              .where((e) => e.localName == 'th' || e.localName == 'td')
              .toList();
          if (only.length != 1) continue;
          final t = latin(only.single.text);
          if (t.length < 200 &&
              RegExp('بروز|به روز|تاریخ').hasMatch(t) &&
              TextPriceEngine.datePattern.hasMatch(t)) {
            tableDate = TextPriceEngine.dateIn(t);
            tableDateRaw = TextPriceEngine.datePattern.stringMatch(t) ?? '';
            if (tableDate != null) break;
          }
        }
      }
      final local = <Quote>[];
      var inherited = false, rowIndex = -1;
      for (final row in rows) {
        rowIndex++;
        final cells = row.children
            .where((e) => e.localName == 'th' || e.localName == 'td')
            .toList();
        final text = cells.map(_cellText).toList();
        if (_isValidHeaderRow(cells, text) &&
            text.any((s) => s.contains('قیمت')) &&
            ((inlinePriceUnits && text.any((s) => s.contains('محصول'))) ||
                (text.any((s) => s.contains('واحد')) &&
                    text.any((s) =>
                        s.contains('ضخامت') ||
                        s.contains('نام کالا') ||
                        s.contains('محصول') ||
                        s.contains('اسم'))) ||
                (text.any((s) => s.contains('محصول')) &&
                    text.any((s) =>
                        RegExp('تاریخ|بروزرسانی|به روز').hasMatch(s))))) {
          headers = text;
          continue;
        }
        if (headingOwned &&
            headers == null &&
            _isValidHeaderRow(cells, text) &&
            (rowIndex == 0 ||
                row.parent?.localName == 'thead' ||
                cells.every((c) => c.localName == 'th')) &&
            text.any(_priceColumn.hasMatch) &&
            text.any((s) =>
                !_priceColumn.hasMatch(s) && _attributeColumn.hasMatch(s)) &&
            !text.any(_statisticColumn.hasMatch)) {
          headers = text;
          continue;
        }
        if (headers == null) continue;
        // A hidden detail cell after the described columns is still the row.
        if (cells.length != headers.length &&
            !(headingOwned && cells.length > headers.length)) {
          continue;
        }
        if (text.any(ProductText.isNonMetal)) continue;
        String field(String pattern) {
          final i = headers!.indexWhere((h) => RegExp(pattern).hasMatch(h));
          return i < 0 ? '' : text[i];
        }

        final hint = ProductText.normalizeLower(productHint).trim();
        var title = text.where((s) {
              final known = ProductText.category(s).isNotEmpty &&
                  (category == 'عمومی' || ProductText.category(s) == category);
              final matchesHint = hint.isNotEmpty &&
                  ProductText.normalizeLower(s).contains(hint);
              return known || matchesHint;
            }).firstOrNull ??
            '';
        var titleBasis = '';
        if (headingOwned) {
          final named = title.replaceFirst(_nameLabel, '');
          if (named != title) {
            title = named;
            titleBasis = 'سلول نام کالا در همان ردیف';
          } else if (title.isEmpty && tableOwner.isNotEmpty) {
            // The heading names the product; the row adds what tells it apart.
            final size = field(r'^(?:سایز|ابعاد)'),
                maker = field('برند|کارخانه|تولید کننده');
            title = [
              tableOwner,
              if (size.isNotEmpty && !tableOwner.contains(size)) size,
              if (maker.isNotEmpty && !tableOwner.contains(maker)) maker
            ].join(' ');
            titleBasis =
                tableOwner == caption ? 'عنوان جدول' : 'سرعنوان پیش از جدول';
            if (maker.isEmpty) inherited = true;
          }
        }
        if (title.isEmpty) continue;
        final heading = cells
            .expand((c) => c.querySelectorAll('h3,h4'))
            .where((h) => ProductText.category(h.text).isNotEmpty)
            .firstOrNull;
        final anchor = cells
            .expand((c) => c.querySelectorAll('a'))
            .where((a) => ProductText.category(a.text).isNotEmpty)
            .firstOrNull;
        if (heading != null) {
          title = latin(heading.text);
        } else if (anchor != null) {
          title = latin(anchor.text);
        }
        final rowCategory = ProductText.category(title);
        if (rowCategory == 'ورق' &&
            sheetKind.isNotEmpty &&
            !title.contains(sheetKind)) {
          title = title.replaceFirst('ورق', 'ورق $sheetKind');
        }
        final priceIndex =
            headers.indexWhere((h) => RegExp(r'^قیمت(?:\s|\(|$)').hasMatch(h));
        final price = priceIndex < 0
            ? ''
            : _cellText(cells[priceIndex], skipDiffTags: true);
        final priceHeader = priceIndex < 0 ? '' : headers[priceIndex];
        final inlineDateMatch = _inlineDatePattern.firstMatch(price);
        final inlineDateRaw = inlineDateMatch?[0] ?? '';
        final inlineDate = inlineDateMatch == null
            ? null
            : TextPriceEngine.dateIn(inlineDateRaw);
        var priceForMoney = inlineDate == null
            ? price
            : price.replaceFirst(inlineDateRaw, ' ').trim();
        final cur = TextPriceEngine.currency('$priceHeader $priceForMoney');
        final spec = ProductText.spec(title, categoryHint: rowCategory);
        final unitText = field(r'^واحد(?:\s|$)');
        final cellUnit = parseUnit(unitText);
        final headerUnit = !headingOwned
            ? 'unknown'
            : (TextPriceEngine.priceUnit(priceHeader) != 'unknown'
                ? TextPriceEngine.priceUnit(priceHeader)
                : (RegExp(r'واحد\s*وزن|فی\s*وزن|هر\s*کیلو')
                        .hasMatch(priceHeader)
                    ? 'kg'
                    : 'unknown'));
        final baseUnit = cellUnit != 'unknown' ? cellUnit : headerUnit;
        final approx = _resolveApproxPrice(priceForMoney, baseUnit);
        if (approx != null) {
          priceForMoney = approx.chosenText;
        }
        final inlineCellUnit = (inlinePriceUnits || headingOwned) &&
                cellUnit == 'unknown' &&
                headerUnit == 'unknown'
            ? TextPriceEngine.priceUnit(priceForMoney)
            : 'unknown';
        final unit = approx != null && approx.unit != 'unknown'
            ? approx.unit
            : cellUnit != 'unknown'
                ? cellUnit
                : headerUnit != 'unknown'
                    ? headerUnit
                    : inlineCellUnit;
        final isNoisePriceText = _rowSpecsNoise.hasMatch(priceForMoney) ||
            (priceForMoney.length > 55 &&
                !RegExp(r'تومان|ریال|≈').hasMatch(priceForMoney));
        final numberPattern = RegExp(
            r'(?<![\d.])(?:\d{1,3}(?:[,٬.]\d{3})+(?:٫\d+)?|\d{1,3}(?: \d{3})+|\d+(?:[٫.]\d+)?)(?![\d.,٬])');
        var prices = isNoisePriceText
            ? <RegExpMatch>[]
            : numberPattern.allMatches(priceForMoney).toList();
        if (prices.length >= 2 &&
            !RegExp(r'تومان|ریال').hasMatch(priceForMoney) &&
            prices.every((m) {
              final n = TextPriceEngine.money(m[0]!);
              return n != null && n < 100 && !m[0]!.contains(',');
            })) {
          prices = <RegExpMatch>[];
        }
        // Drop a trailing small change/fluctuation number (e.g. 880,000 alongside
        // 33,000,000 & 36,300,000) when two prices form a VAT pair.
        if (prices.length == 3) {
          final nums = [
            for (final m in prices) TextPriceEngine.money(m[0]!) ?? 0
          ];
          final sortedIdx = [0, 1, 2]
            ..sort((a, b) => nums[a].compareTo(nums[b]));
          final small = nums[sortedIdx[0]];
          final mid = nums[sortedIdx[1]];
          final big = nums[sortedIdx[2]];
          if (small > 0 && small < mid * 0.25 && _hasTaxRatio([mid, big])) {
            prices = [prices[sortedIdx[1]], prices[sortedIdx[2]]];
          }
        }
        final priceNums = [for (final m in prices) TextPriceEngine.money(m[0]!)]
            .whereType<double>()
            .toList();
        final isTaxPair = _hasTaxRatio(priceNums);
        var taxPairNote = '';
        if (headingOwned && isTaxPair && prices.length == 2) {
          final a = priceNums[0], b = priceNums[1];
          final loIdx = a <= b ? 0 : 1;
          final hiIdx = a <= b ? 1 : 0;
          final loText = prices[loIdx][0]!.replaceAll('٬', ',');
          final hiText = prices[hiIdx][0]!.replaceAll('٬', ',');
          taxPairNote = '$loText (بدون مالیات) • $hiText (با مالیات)';
          prices = [prices[loIdx]];
        }
        final rawPrice = (prices.length == 1
                ? prices.single[0]!
                : prices.length > 1
                    ? prices.map((m) => m[0]!).join(' ')
                    : priceForMoney)
            .replaceAll('٬', ',');
        final amount =
            RegExp(r'استعلام|تماس|ناموجود').hasMatch(priceForMoney) ||
                    prices.length != 1
                ? null
                : TextPriceEngine.money(rawPrice);
        final valid = amount != null && amount.isFinite && amount > 0;
        final thicknessRaw = field('ضخامت');
        final thickness = number(thicknessRaw)?.toString() ?? spec.thickness;
        final width = field('عرض'), length = field('طول');
        final lengthHeader =
            headers.firstWhere((h) => h.contains('طول'), orElse: () => '');
        final dims = field('ابعاد').isNotEmpty
            ? field('ابعاد')
            : ProductText.dimension.hasMatch(field('سایز'))
                ? ProductText.dimension.stringMatch(field('سایز'))!
                : (width.isNotEmpty && length.isNotEmpty
                    ? '$length × $width'
                    : '');
        final rowDate = field('تاریخ|بروزرسانی|به روز'),
            announced = rowDate.isNotEmpty
                ? sourceDate(rowDate)
                : (inlineDate ?? tableDate ?? precedingDate);
        final pieceKg = _explicitPieceKg(title);
        final brand = field('برند|کارخانه|تولید کننده'),
            grade = field('گرید|استاندارد');
        final scope = table.querySelector('caption')?.text ?? '';
        final identity = '$tableIndex|$title|$brand|$dims|$unit|$cur';
        final count = seen.update(identity, (v) => v + 1, ifAbsent: () => 0);
        final issues = [
          if (!valid)
            prices.length > 1
                ? 'مبلغ چندگانه؛ مبنای واحد/مالیات روشن نیست'
                : 'تماس/استعلام؛ نه قیمت صفر',
          if (cur == 'نامشخص') 'ارز جدول تصریح نشده',
          if (unit == 'unknown') 'واحد قیمت تصریح نشده',
          if (announced == null) 'تاریخ نرخ نامشخص'
        ];
        local.add(Quote(
            id: '$endpoint:${TextPriceEngine.key(identity)}:$count',
            endpoint: endpoint,
            seller: seller,
            sellerCity: city,
            title: title,
            category: rowCategory,
            brand: brand.isEmpty ? 'نامشخص' : brand,
            grade: grade.isEmpty ? null : grade,
            thickness: thickness,
            dimensions: dims,
            amount: valid && cur != 'نامشخص' ? amount : null,
            currency: cur,
            unit: unit,
            fetchedAt: fetchedAt,
            sourceUrl: url,
            sourceDateRaw: announced?.toIso8601String() ?? '',
            loading: field('بارگیری|محل تحویل').isNotEmpty
                ? field('بارگیری|محل تحویل')
                : scope.isEmpty
                    ? 'نامشخص'
                    : scope,
            material: materialOf(title),
            tax: taxPairNote.isNotEmpty
                ? 'بدون ارزش افزوده'
                : TextPriceEngine.tax(field('مالیات|ارزش افزوده')) == 'نامشخص'
                    ? precedingTax
                    : TextPriceEngine.tax(field('مالیات|ارزش افزوده')),
            terms:
                field('شرایط|تسویه').isEmpty ? 'نامشخص' : field('شرایط|تسویه'),
            lengthM: RegExp(r'\bm\b|متر').hasMatch(lengthHeader)
                ? number(length)
                : null,
            pieceKg: pieceKg != null && pieceKg > 0 ? pieceKg : null,
            status: issues.isEmpty
                ? 'جدول عمومی؛ موجودی نیازمند تأیید'
                : issues.join('؛ '),
            details: {
              for (var i = 0; i < headers.length; i++)
                if (headers[i].isNotEmpty) headers[i]: text[i],
              if (valid || prices.length > 1) 'مبلغ استخراج‌شده': rawPrice,
              if (prices.length > 1) 'مبلغ چندگانه': 'بله',
              if (isTaxPair) 'تفکیک منبع': 'با و بدون ارزش افزوده',
              if (taxPairNote.isNotEmpty) 'مبالغ منبع': taxPairNote,
              if (approx != null) 'معادل تبدیل منبع': approx.approxNote,
              if (rowDate.isNotEmpty && announced == null)
                'تاریخ نامعتبر': 'بله',
              'مبنای ارز': cur == 'نامشخص'
                  ? 'نامشخص؛ از نام سایت حدس زده نشد'
                  : 'سرستون/سلول قیمت',
              'مبنای واحد': unit == 'unknown'
                  ? 'نامشخص'
                  : cellUnit != 'unknown'
                      ? 'سلول واحد جدول'
                      : headerUnit != 'unknown'
                          ? 'واحد نوشته‌شده در سرستون قیمت'
                          : 'عبارت صریح هر واحد در سلول قیمت',
              'مبنای تاریخ': announced == null
                  ? 'نامشخص'
                  : rowDate.isNotEmpty
                      ? 'تاریخ ردیف جدول'
                      : inlineDate != null
                          ? 'تاریخ نوشته‌شده در سلول قیمت'
                          : tableDate != null
                              ? 'تاریخ نوشته‌شده درون جدول'
                              : 'تاریخ صریح پیش از جدول',
              if (announced != null) 'دقت تاریخ نرخ': 'روز',
              if (titleBasis.isNotEmpty) 'مبنای نام کالا': titleBasis,
              if (rowDate.isEmpty && inlineDate != null)
                'تاریخ متن منبع': inlineDateRaw
              else if (rowDate.isEmpty && tableDate != null)
                'تاریخ متن منبع': tableDateRaw
              else if (rawDate.isNotEmpty)
                'تاریخ متن منبع': rowDate.isNotEmpty ? rowDate : rawDate,
              'شاهد ردیف': text.join(' | '),
              'حدود منبع': 'جدول عمومی؛ انتشار مستقل پیام در دسترس نیست'
            }));
      }
      tableIndex++;
      if (inherited) {
        owned.putIfAbsent(tableOwner, () => []).add(local);
      } else {
        out.addAll(local);
      }
    }

    void visit(Node node) {
      if (node is Element) {
        if (['script', 'style', 'nav', 'footer', 'noscript', 'time']
            .contains(node.localName)) return;
        if (node.localName == 'table') {
          table(node);
          return;
        }
        final text = latin(node.text);
        if ((inlinePriceUnits ? RegExp(r'^h[12]$') : RegExp(r'^h[1-6]$'))
                .hasMatch(node.localName ?? '') &&
            ProductText.category(text).isNotEmpty) {
          precedingDate = null;
          rawDate = '';
          precedingTax = 'نامشخص';
        }
        // The title of what follows: a heading, or the <header> a section
        // gives itself. One that names a product owns the tables after it;
        // one that announces a median, a chart or a comparison disowns them.
        if (headingOwned &&
            text.length < 160 &&
            RegExp(r'^(?:h[1-6]|header)$').hasMatch(node.localName ?? '')) {
          if (_statisticTitle.hasMatch(text)) {
            owner = '';
          } else {
            final phrase = ownerPhrase(node.text);
            if (phrase.isNotEmpty) owner = phrase;
          }
        }
        if (text.length < 120 && TextPriceEngine.tax(text) != 'نامشخص') {
          precedingTax = TextPriceEngine.tax(text);
        }
        if (text.length < 120 &&
            text.contains('ورق') &&
            (RegExp(r'^h[1-6]$').hasMatch(node.localName ?? '') ||
                text.startsWith('لیست قیمت'))) {
          sheetKind =
              RegExp('سیاه|روغنی|گالوانیزه|آجدار|استیل').firstMatch(text)?[0] ??
                  '';
        }
        // Only a small dated block preceding the table, never a whole article
        // with a date somewhere in its footer, is a price-date candidate.
        if (text.length < 120 && TextPriceEngine.datePattern.hasMatch(text)) {
          final bare = TextPriceEngine.datePattern.stringMatch(text);
          if (text == bare ||
              RegExp(r'^(?:شنبه|یکشنبه|دوشنبه|سه\s*شنبه|چهارشنبه|پنج\s*شنبه|جمعه)\s')
                  .hasMatch(text) ||
              RegExp('تاریخ|بروزرسانی|به روز|لیست قیمت').hasMatch(text)) {
            precedingDate = TextPriceEngine.dateIn(text);
            rawDate = text;
          }
        }
      }
      for (final child in node.nodes) {
        visit(child);
      }
    }

    visit(doc.body ?? doc);
    for (final tables in owned.values) {
      // One heading, one indistinguishable table: its rows are that product.
      // Several: what separates them is not written where it can be read.
      if (tables.length == 1) out.addAll(tables.single);
    }
    return out;
  }
}
