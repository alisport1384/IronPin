import 'dart:async';

import 'package:flutter/material.dart';

import '../data/controller.dart';
import '../data/sources.dart';
import '../domain/market.dart';
import '../domain/money.dart';
import '../domain/tax_policy.dart';
import '../domain/source_browser.dart';
import '../domain/source_catalog.dart';
import '../domain/workbook_products.dart';
import 'common.dart';
import 'source_picker.dart';
import 'tax_chip.dart';

class SourcesPage extends StatefulWidget {
  final MarketController c;
  final bool active;
  const SourcesPage({super.key, required this.c, this.active = true});

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  static const _previewLimit = 6;
  String? _productId;
  String? _endpointId;
  final _search = TextEditingController();
  final _fields = <SourceField, String>{};
  Timer? _delay;
  int _run = 0;
  bool _filtering = false;
  bool _showAllSources = false;
  List<Quote> _allRows = const [];

  // A refresh publishes a *new* list, even if its length has not changed.
  // Do not read a single quote on entry or re-index on progress notifications.
  List<Quote>? _snapshot;
  int _size = 0;
  Map<String, List<Quote>>? _groups;
  Map<String, String> _names = const {};
  List<Quote> _rows = const [];

  bool get _sameArchive =>
      identical(_snapshot, widget.c.quotes) && _size == widget.c.quotes.length;
  bool _cancelled(int run) =>
      !mounted || run != _run || !widget.active || !_sameArchive;

  void _cancel() {
    ++_run;
    _delay?.cancel();
    _filtering = false;
  }

  @override
  void dispose() {
    _cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SourcesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_productId == null) return;
    if (!_sameArchive || oldWidget.c != widget.c) {
      _reload();
    } else if (oldWidget.active != widget.active) {
      _cancel();
      if (widget.active) {
        if (_groups == null) {
          _reload();
        } else if (_endpointId != null) {
          _applyFilters();
        }
      }
    }
  }

  List<Quote>? get _baseRows => _showAllSources
      ? _allRows
      : _endpointId == null
          ? null
          : _groups?[_endpointId];

  void _resetEndpoint(String? id, {bool clearFilters = true}) {
    _endpointId = id;
    if (clearFilters) {
      _fields.clear();
      _search.clear();
    }
    _rows = _showAllSources && id == null ? _allRows : _groups?[id] ?? const [];
  }

  void _toggleAllSources(bool value) {
    setState(() {
      _cancel();
      _showAllSources = value;
      final source = _baseRows;
      _rows = source ?? const [];
      if (source != null) _applyFilters();
    });
  }

  void _selectProduct(String id) {
    if (_productId == id) return;
    setState(() {
      _productId = id;
      _showAllSources = false;
      _allRows = const [];
      _resetEndpoint(null);
      _reload();
    });
  }

  void _reload() {
    _cancel();
    _groups = null;
    _names = const {};
    _allRows = const [];
    _rows = const [];
    _snapshot = widget.c.quotes;
    _size = _snapshot!.length;
    if (widget.active) unawaited(_load(_run, _snapshot!, _productId!));
  }

  Future<void> _load(int run, List<Quote> snapshot, String product) async {
    // Let the tap complete before the first short slice of work.
    await Future<void>.delayed(Duration.zero);
    final groups = await indexSources(snapshot, product, () => _cancelled(run));
    if (groups == null || _cancelled(run)) return;
    final names = <String, String>{};
    // Resolve labels by ID once. A display lookup does not need to parse and
    // canonicalise every URL, or scan all the endpoints for each matching ID.
    final c = widget.c;
    final descriptors = [
      ...endpoints,
      ...c.discoveredSources,
      ...c.finderSources
    ];
    await visitSourceItems(descriptors, (item) {
      if (groups.containsKey(item.id)) names[item.id] ??= item.name;
    }, () => _cancelled(run));
    if (_cancelled(run)) return;
    final allRows = [for (final rows in groups.values) ...rows];
    setState(() {
      _groups = groups;
      _names = names;
      _allRows = allRows;
      if (!_showAllSources && !groups.containsKey(_endpointId)) {
        _resetEndpoint(null);
      }
      _rows = _baseRows ?? const [];
    });
    if (_showAllSources || _endpointId != null) _applyFilters();
  }

  void _selectEndpoint(String id) {
    if (_endpointId == id && !_showAllSources) return;
    setState(() {
      _cancel();
      _showAllSources = false;
      _resetEndpoint(id, clearFilters: false);
      _applyFilters();
    });
  }

  void _applyFilters({bool typing = false}) {
    _cancel();
    final source = _baseRows!;
    final query = _search.text.trim();
    if (query.isEmpty && _fields.isEmpty) {
      _rows = source;
      return;
    }
    _filtering = true;
    final run = _run;
    final fields = Map.of(_fields);
    _delay = Timer(typing ? const Duration(milliseconds: 220) : Duration.zero,
        () async {
      final result =
          await filterSourceRows(source, fields, query, () => _cancelled(run));
      if (result == null || _cancelled(run)) return;
      setState(() {
        _rows = result;
        _filtering = false;
      });
    });
  }

  Future<void> _pickSource() async {
    final groups = _groups!;
    final value = await pickSourceValue(context,
        title: 'انتخاب منبع',
        values: groups.keys,
        names: _names,
        selected: _endpointId,
        allowAll: false);
    if (!mounted || !identical(groups, _groups) || value == null) return;
    _selectEndpoint(value);
  }

  Future<void> _pickField(SourceField field) async {
    final source = _baseRows!;
    final value = await pickSourceValue(context,
        title: field.label,
        values: source.map(field.read),
        selected: _fields[field]);
    if (!mounted || !identical(source, _baseRows) || value == null) {
      return;
    }
    setState(() {
      if (value.isEmpty) {
        _fields.remove(field);
      } else {
        _fields[field] = value;
      }
      _applyFilters();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();
    final groups = _groups;
    final rows = _rows;
    return CustomScrollView(
      key: const PageStorageKey('source-browser'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('جست‌وجوی منابع',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text(
                  'فقط ردیف‌هایی که روی این دستگاه از منبع دریافت شده‌اند؛ قیمت یا مشخصات بیرون از منبع ساخته نمی‌شود.',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                const SizedBox(height: 14),
                const Text('کالا',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in workbookProducts.entries)
                      ChoiceChip(
                        label: Text(entry.value,
                            style: const TextStyle(fontSize: 12)),
                        selected: entry.key == _productId,
                        onSelected: (_) => _selectProduct(entry.key),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                TaxChip(c: widget.c),
                const SizedBox(height: 8),
                if (widget.c.quotes.isEmpty ||
                    (groups != null && groups.isEmpty))
                  _notice(
                      'برای این کالا هنوز ردیف دریافت‌شده‌ای در آرشیو دستگاه نیست.')
                else if (_productId == null)
                  _notice('برای دیدن منابع، یک کالا را انتخاب کنید.')
                else if (groups == null) ...[
                  _sectionLabel('در حال یافتن منابع…'),
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ] else ...[
                  _sectionLabel(
                      'منبع‌های دارای این کالا (${fmt(groups.length)})'),
                  const SizedBox(height: 7),
                  _sourceChoices(groups),
                  SwitchListTile(
                    key: const ValueKey('source-all-items-toggle'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                        'نمایش همهٔ آیتم‌های این کالا از همهٔ منابع'),
                    subtitle:
                        const Text('خاموش: نمایش آیتم‌های منبع انتخاب‌شده'),
                    value: _showAllSources,
                    onChanged: _toggleAllSources,
                  ),
                  if (_endpointId == null && !_showAllSources) ...[
                    const SizedBox(height: 8),
                    _notice(
                        'یک منبع را انتخاب کنید تا مشخصات همان کالا نمایش داده شود.'),
                  ] else ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: _search,
                      key: const ValueKey('source-spec-search'),
                      decoration: const InputDecoration(
                        labelText: 'جست‌وجو در مشخصات و نام محصول',
                        hintText: 'مثلاً سایز، ضخامت، کارخانه یا نوع',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                      onChanged: (_) =>
                          setState(() => _applyFilters(typing: true)),
                    ),
                    const SizedBox(height: 9),
                    Row(children: [
                      Expanded(child: _filterButton(SourceField.factory)),
                      const SizedBox(width: 8),
                      Expanded(child: _filterButton(SourceField.location)),
                    ]),
                    const SizedBox(height: 9),
                    _filterButton(SourceField.city),
                    const SizedBox(height: 9),
                    _filterButton(SourceField.title),
                    const SizedBox(height: 12),
                    if (_filtering)
                      const LinearProgressIndicator()
                    else ...[
                      _sectionLabel('ردیف‌های منبع (${fmt(rows.length)})'),
                      const SizedBox(height: 7),
                      if (rows.isEmpty)
                        _notice('با این فیلترها ردیفی پیدا نشد.'),
                    ],
                  ],
                ],
              ],
            ),
          ),
        ),
        if (!_filtering && rows.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => _quoteCard(rows[index]),
                childCount: rows.length,
              ),
            ),
          ),
      ],
    );
  }

  Widget _sourceChoices(Map<String, List<Quote>> groups) {
    // Keep the header bounded even with thousands of discovered sources.
    final ids = groups.keys.take(_previewLimit).toList();
    final selected = _endpointId;
    if (selected != null && !ids.contains(selected)) ids.last = selected;
    ids.sort((a, b) => (_names[a] ?? a).compareTo(_names[b] ?? b));
    return Wrap(spacing: 7, runSpacing: 7, children: [
      for (final id in ids)
        ChoiceChip(
          avatar: Icon(Icons.storefront_outlined,
              size: 16, color: id == selected ? teal : muted),
          label: Text(_names[id] ?? id,
              maxLines: 1, overflow: TextOverflow.ellipsis),
          selected: id == selected,
          onSelected: (_) => _selectEndpoint(id),
        ),
      if (groups.length > _previewLimit)
        OutlinedButton.icon(
          key: const ValueKey('source-picker-all'),
          onPressed: _pickSource,
          icon: const Icon(Icons.search, size: 17),
          label: Text('همهٔ منابع (${fmt(groups.length)})'),
        ),
    ]);
  }

  Widget _filterButton(SourceField field) => InkWell(
        key: ValueKey('source-field-${field.name}'),
        onTap: () => _pickField(field),
        child: InputDecorator(
          decoration: InputDecoration(labelText: field.label, isDense: true),
          child: Row(children: [
            Expanded(
                child: Text(_fields[field] ?? 'همه',
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
            const Icon(Icons.arrow_drop_down, size: 20),
          ]),
        ),
      );

  Widget _quoteCard(Quote q) {
    final facts = _facts(q);
    if (q.thicknessLabel.trim().isNotEmpty) {
      facts.putIfAbsent('ضخامت', () => q.thicknessLabel.trim());
    }
    final rawAmount = q.details['مبلغ استخراج‌شده'] ?? '';
    final announced = q.amount;
    final amount = announced != null && announced.isFinite && announced > 0
        ? announced
        : q.taxPairBaseTextAmount ??
            (q.hasUsableTextAmount ? number(rawAmount) : null);
    final tomanAmount = toman(amount, q.currency);
    final shownAmount =
        tomanAmount == null ? amount : TaxPolicy.apply(tomanAmount);
    final currencyLabel = tomanAmount == null ? q.currency : 'تومان';
    final amountText = shownAmount == null
        ? (q.status.toLowerCase().contains('contact') ||
                q.status.contains('تماس')
            ? 'تماس برای قیمت'
            : q.status.contains('ناموجود')
                ? 'ناموجود'
                : 'قیمت در منبع ثبت نشده')
        : '${fmt(shownAmount, decimals: shownAmount % 1 == 0 ? 0 : 2)} ${currencyLabel.isNotEmpty ? currencyLabel : 'ارز نامشخص'}'
            '${q.unit.isNotEmpty ? ' / ${unitLabel(q.unit)}' : ''}';
    final dateLabelText = q.sourceDateRaw.trim().isEmpty
        ? 'تاریخ منبع اعلام نشده • دریافت روی دستگاه: ${dateLabel(q.fetchedAt)}'
        : 'تاریخ منبع: ${q.sourceDateRaw}';

    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(q.title,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 7),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in facts.entries)
                if (entry.value.isNotEmpty) _factChip(entry.key, entry.value),
            ],
          ),
          if (facts.values.every((value) => value.isEmpty))
            const Text('مشخصات ساختاریافتهٔ بیشتری در این ردیف نیست.',
                style: TextStyle(fontSize: 11, color: muted)),
          const SizedBox(height: 10),
          Text(amountText,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: amount == null ? muted : teal,
              )),
          const SizedBox(height: 5),
          Text(dateLabelText,
              style: const TextStyle(fontSize: 11, color: muted)),
          if (q.loading.isNotEmpty || q.loadingCity.isNotEmpty)
            Text(
                'بارگیری: ${[
                  q.loading,
                  q.loadingCity
                ].where((e) => e.isNotEmpty).join('، ')}',
                style: const TextStyle(fontSize: 11, color: muted)),
          if (q.sourceUrl.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => openLink(context, q.sourceUrl),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('بازکردن ردیف منبع'),
              ),
            ),
        ]),
      ),
    );
  }

  Map<String, String> _facts(Quote q) {
    String direct(List<String> labels, [String fallback = '']) =>
        SourceCatalog.evidence(q, labels, fallback: fallback);
    switch (_productId) {
      case 'plate':
      case 'cut_plate':
        return {
          'نوع / جنس': SourceCatalog.productType(q, _productId!),
          'ضخامت': SourceCatalog.thickness(q),
        };
      case 'channel':
        return {
          'ارتفاع': SourceCatalog.size(q),
          'وزن': SourceCatalog.weight(q),
        };
      case 'rebar':
        return {
          'نوع': SourceCatalog.productType(q, _productId!),
          'قطر': SourceCatalog.size(q),
          'طول': SourceCatalog.length(q),
        };
      case 'angle':
        return {
          'ضخامت': SourceCatalog.thickness(q),
          'طول × عرض': SourceCatalog.dimensions(q),
          'طول شاخه': SourceCatalog.length(q),
        };
      case 'stud':
        return {
          'قطر': direct(['قطر'], SourceCatalog.size(q)),
          'طول': direct(['طول', 'ارتفاع'], SourceCatalog.length(q)),
        };
      case 'wallpost':
        return {
          'جان': SourceCatalog.web(q),
          'بال': SourceCatalog.flange(q),
        };
      case 'rhs':
        return {
          'طول': SourceCatalog.length(q),
          'ارتفاع': direct(['ارتفاع', 'ارتفاع مقطع']),
          'ضخامت': SourceCatalog.thickness(q),
          'ابعاد مقطع': SourceCatalog.dimensions(q),
        };
      case 'tee':
        return {
          'نوع لبه': SourceCatalog.productType(q, _productId!),
          'نمره': SourceCatalog.size(q),
        };
      case 'beam':
      case 'hbeam':
        return {
          'نوع': SourceCatalog.productType(q, _productId!),
          'سایز': SourceCatalog.size(q),
          'وزن': SourceCatalog.weight(q),
        };
      default:
        return const {};
    }
  }

  Widget _factChip(String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xfff1f6f7),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text('$label: $value', style: const TextStyle(fontSize: 11)),
      );

  Widget _sectionLabel(String text) => Text(text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700));

  Widget _notice(String text) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xffe2e9ed)),
        ),
        child: Text(text, style: const TextStyle(fontSize: 12, color: muted)),
      );
}
