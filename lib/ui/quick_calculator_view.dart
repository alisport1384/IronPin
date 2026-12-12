import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/market.dart';
import '../domain/market_tables.dart';
import '../domain/product_converter.dart';
import '../domain/quick_calculator_tables.dart';
import '../domain/quick_calculator_excel_catalog.dart';
import '../domain/workbook_products.dart';
import 'common.dart';

bool _isQuickDimension(String key) =>
    key.endsWith('Mm') || key == 'pieceLengthM' || key == 'threadLengthCm';

String _canonicalDimensionUnit(String key) => switch (key) {
      'pieceLengthM' => 'm',
      'threadLengthCm' => 'cm',
      _ => 'mm',
    };

class _QuickServiceDraft {
  final TextEditingController name;
  final TextEditingController quantity;
  final TextEditingController rate;
  String unit;

  _QuickServiceDraft(String label, this.unit)
      : name = TextEditingController(text: label),
        quantity = TextEditingController(text: '۱'),
        rate = TextEditingController();

  void dispose() {
    name.dispose();
    quantity.dispose();
    rate.dispose();
  }
}

class _QuickItemDraft {
  String productId;
  bool manualChanges = false;
  bool heavy = false;
  bool useTable = false;
  bool useExcelCatalog = false;
  String? excelPresetId;
  String? excelFactoryFilter;
  String? presetId;
  final Map<String, TextEditingController> fields = {};
  final Map<String, String> dimensionUnits = {};
  final TextEditingController threadLength = TextEditingController(text: '۰');
  final TextEditingController count = TextEditingController(text: '۱');
  final TextEditingController pricePerKg = TextEditingController();
  final List<_QuickServiceDraft> services = [];

  _QuickItemDraft(this.productId) {
    _initFields();
  }

  ConverterProductSpec get spec =>
      converterProducts.firstWhere((p) => p.id == productId);
  MarketPresetGroup? get presetGroup =>
      quickCalculatorPresetGroups[productId] ?? marketPresetGroups[productId];
  List<QuickCalculatorExcelPreset> get excelPresets =>
      quickCalculatorExcelPresets[productId] ?? const [];
  List<String> get excelFactories => excelPresets
      .map((p) => p.manufacturer)
      .whereType<String>()
      .toSet()
      .toList()
    ..sort();
  List<QuickCalculatorExcelPreset> get visibleExcelPresets =>
      excelFactoryFilter == null
          ? excelPresets
          : excelPresets
              .where((p) => p.manufacturer == excelFactoryFilter)
              .toList();
  QuickCalculatorExcelPreset? get excelPreset =>
      visibleExcelPresets.where((p) => p.id == excelPresetId).firstOrNull ??
      (visibleExcelPresets.isEmpty ? null : visibleExcelPresets.first);

  List<MarketPresetItem> get presets {
    final group = presetGroup;
    if (group == null) return const [];
    return heavy && group.heavyItems.isNotEmpty
        ? group.heavyItems
        : group.lightItems;
  }

  MarketPresetItem? get preset {
    for (final p in presets) {
      if (p.id == presetId) return p;
    }
    return presets.isEmpty ? null : presets.first;
  }

  String? _preferredPresetId(List<MarketPresetItem> items) {
    final preferred = switch (productId) {
      'angle' => '30x30x3',
      'channel' => '12',
      'rhs' => '40x40',
      'rebar' => '16',
      'beam' => '14',
      'stud' => '19x100',
      _ => null,
    };
    return items.any((p) => p.id == preferred)
        ? preferred
        : items.firstOrNull?.id;
  }

  void _initFields() {
    manualChanges = false;
    for (final c in fields.values) {
      c.dispose();
    }
    fields.clear();
    dimensionUnits.clear();
    for (final f in spec.fields) {
      fields[f.key] = TextEditingController(
          text: fmt(f.initial, decimals: f.integerOnly ? 0 : 2));
      if (_isQuickDimension(f.key)) {
        dimensionUnits[f.key] = f.key == 'pieceLengthM' ? 'm' : 'mm';
      }
    }
    if (productId == 'channel') {
      fields['manualKgm'] = TextEditingController();
    }
    if (productId == 'wallpost') {
      fields['webWidthCm'] = TextEditingController(text: '۱۰٫۵');
      fields['flangeWidthCm'] = TextEditingController(text: '۶');
      fields['pieceLengthM']!.text = '۳';
      dimensionUnits['pieceLengthM'] = 'm';
    }
    if (productId == 'plate') {
      // Keep the familiar manual sheet inputs in centimetres.
      fields['widthMm']!.text = '۱۰۰';
      fields['pieceLengthM']!.text = '۲۰۰';
      dimensionUnits['widthMm'] = 'cm';
      dimensionUnits['pieceLengthM'] = 'cm';
    }
    if (productId == 'cut_plate') {
      fields['widthMm']!.text = '۱۰۰';
      fields['lengthMm']!.text = '۲۰۰';
      dimensionUnits['widthMm'] = 'cm';
      dimensionUnits['lengthMm'] = 'cm';
    }
    dimensionUnits['threadLengthCm'] = 'cm';
    threadLength.text = '۰';
    final group = presetGroup;
    useExcelCatalog = false;
    excelFactoryFilter = null;
    excelPresetId = excelPresets.firstOrNull?.id;
    if (productId == 'channel' && fields['manualKgm'] != null) {
      final firstWeight = excelPresets.firstOrNull?.kgPerMetre;
      if (firstWeight != null) {
        fields['manualKgm']!.text = fmt(firstWeight, decimals: 4);
      }
    }
    useTable = const {'angle', 'channel', 'rebar', 'stud', 'beam'}
            .contains(productId) &&
        group != null &&
        group.lightItems.isNotEmpty;
    heavy = false;
    presetId = _preferredPresetId(group?.lightItems ?? const []);
    if (productId == 'rebar' || productId == 'ghameh') {
      fields['pieceLengthM']?.text = '۶';
    }
    count.text = '۱';
    pricePerKg.clear();
  }

  void changeProduct(String id) {
    productId = id;
    _initFields();
    for (final s in services) {
      s.dispose();
    }
    services.clear();
  }

  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    threadLength.dispose();
    count.dispose();
    pricePerKg.dispose();
    for (final s in services) {
      s.dispose();
    }
  }
}

class _QuickItemEvaluation {
  final ProductConversionResult conversion;
  final OrderCostResult? cost;
  final String formula;
  final String? workbookComparison;
  const _QuickItemEvaluation(
      this.conversion, this.cost, this.formula, this.workbookComparison);
}

/// Quick multi-line steel estimator. Uses the calculator's established product
/// and service engine; market weights remain visibly identified as references.
class QuickCalculatorView extends StatefulWidget {
  final bool workbookOnly;
  final bool manualEditMode;

  const QuickCalculatorView(
      {super.key, this.workbookOnly = false, this.manualEditMode = false});

  @override
  State<QuickCalculatorView> createState() => _QuickCalculatorViewState();
}

class _QuickCalculatorViewState extends State<QuickCalculatorView> {
  final List<_QuickItemDraft> _items = [_QuickItemDraft('plate')];
  final TextEditingController _shipping = TextEditingController(text: '۰');
  final TextEditingController _tax = TextEditingController(text: '۰');
  bool _taxOnServices = true;

  static const _products = <String, String>{
    'plate': 'ورق',
    'angle': 'نبشی',
    'channel': 'ناودانی',
    'rebar': 'میلگرد',
    'beam': 'تیرآهن IPE',
    'hbeam': 'تیرآهن هاش (HEA / HEB) ',
    'stud': 'گل‌میخ',
    'ghameh': 'بلت / بولت رزوه‌دار',
    'wallpost': 'وال‌پست ورقی',
    'cut_plate': 'لچکی مثلثی',
    'rhs': 'پروفیل / قوطی',
    'tee': 'سپری',
    'unit_item': 'تیرچه / قطعه با وزن هر عدد',
  };
  static const _workbookProducts = workbookProducts;
  Map<String, String> get _visibleProducts =>
      widget.workbookOnly ? _workbookProducts : _products;

  @override
  void initState() {
    super.initState();
    if (widget.workbookOnly) {
      final item = _items.first;
      item.useExcelCatalog = true;
      _applyExcelPreset(item, item.excelPreset);
    }
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.dispose();
    }
    _shipping.dispose();
    _tax.dispose();
    super.dispose();
  }

  double _read(TextEditingController ctl, String label, {double? emptyValue}) {
    if (ctl.text.trim().isEmpty && emptyValue != null) return emptyValue;
    final v = number(ctl.text);
    if (v == null || !v.isFinite) {
      throw FormatException('$label: عدد معتبر وارد کنید.');
    }
    return v;
  }

  double _normaliseDimension(_QuickItemDraft item, String key, double value) {
    final canonical = _canonicalDimensionUnit(key);
    return ProductConverter.convertLengthUnit(
      value,
      fromUnit: item.dimensionUnits[key] ?? canonical,
      toUnit: canonical,
    );
  }

  String _formulaDescription(_QuickItemDraft item) => switch (item.productId) {
        'cut_plate' =>
          'لچکی: وزن ورق مستطیلی با همین ابعاد و چگالی ۷۸۵۰ محاسبه و بر ۲ تقسیم می‌شود.',
        'plate' =>
          'ورق: kg = ضخامت(mm) × عرض(m) × طول(m) × ۷٫۸۵؛ معادل چگالی فولاد ۷۸۵۰ kg/m³.',
        'rebar' =>
          'میلگرد: kg/m = ۰٫۰۰۶۱۷ × قطر(mm)²؛ وزن شاخه = kg/m × طول(m). این همان ضریب مرجع ذکرشده در workbook است.',
        'angle' =>
          'نبشی: kg/m = ۰٫۰۰۷۸۵ × ضخامت(mm) × (بال۱ + بال۲ − ضخامت)(mm)؛ وزن شاخه = kg/m × طول(m). شعاع گوشه نادیده گرفته می‌شود.',
        'channel' =>
          'ناودانی: kg/شاخه = وزن مرجع هر متر (kg/m) × طول شاخه(m). برای UPN/UPE و سبک/سنگین، kg/m باید از مرجع همان سری/کارخانه بیاید؛ ارتفاع تنها کافی نیست.',
        'beam' ||
        'hbeam' =>
          'تیرآهن: kg/شاخه = وزن مرجع کارخانه یا استاندارد (kg/m) × طول شاخه(m). سری و سایز تعیین‌کنندهٔ انتخاب وزن مرجع‌اند.',
        'rhs' =>
          'قوطی: kg/m = [عرض×ارتفاع − (عرض−۲t)(ارتفاع−۲t)](mm²) × ۰٫۰۰۷۸۵؛ وزن شاخه = kg/m × طول(m). گوشه‌ها ساده فرض می‌شوند.',
        'wallpost' =>
          'وال‌پست ورقی: kg = ضخامت(mm) × (جان + ۲×بال)(cm) × طول(cm) × ۰٫۰۰۰۷۸۵؛ بدون برگشت، سوراخ و اثر خم.',
        'tee' =>
          'سپری: kg/m = [جان×ارتفاع + بال×ضخامت‌بال − جان×ضخامت‌بال](mm²) × ۰٫۰۰۷۸۵؛ وزن شاخه = kg/m × طول(m).',
        'unit_item' =>
          'قطعه/تیرچه: وزن کل = وزن هر عدد (kg) × تعداد؛ تیرچه یک بازهٔ تقریبی و وابسته به طراحی دارد.',
        'stud' =>
          'گل‌میخ: برآورد هندسی از ابعاد بدنه/سر و چگالی ۷۸۵۰ kg/m³؛ وزن سازنده یا باسکول برای خرید معتبرتر است.',
        'ghameh' =>
          'بلت: وزن بدنه از میلگرد محاسبه و کاهش حجم رزوهٔ برشی متریک به‌طور تقریبی از آن کم می‌شود.',
        _ => item.spec.note,
      };

  _QuickItemEvaluation _evaluate(_QuickItemDraft item) {
    final selected = item.preset;
    final excelSelected =
        item.useExcelCatalog && !item.manualChanges ? item.excelPreset : null;
    final useTable = !item.manualChanges && item.useTable && selected != null;
    final useExcel = excelSelected != null;
    final values = <String, double>{};
    for (final field in item.spec.fields) {
      final neededForTable = field.key == 'piecesPerBundle' ||
          (item.spec.hasMetres && field.key == 'pieceLengthM');
      final valueFromExcel =
          useExcel && excelSelected.fieldValues.containsKey(field.key);
      var value = useExcel &&
              field.key == 'pieceLengthM' &&
              _usesBranchLengthChoice(item)
          ? _read(item.fields[field.key]!, 'طول شاخه')
          : valueFromExcel
              ? excelSelected.fieldValues[field.key]!
              : useTable && !neededForTable
                  ? field.initial
                  : _read(item.fields[field.key]!, field.label);
      if (item.productId == 'ghameh' && field.key == 'accessoriesKg') {
        // The quick-tab bolt model matches rebar: body weight only.
        value = 0;
      }
      if (_isQuickDimension(field.key) &&
          (!valueFromExcel ||
              (field.key == 'pieceLengthM' && _usesBranchLengthChoice(item)))) {
        value = _normaliseDimension(item, field.key, value);
      }
      values[field.key] = value;
    }
    if (item.productId == 'wallpost' && !useExcel && !item.manualChanges) {
      final webCm = _read(item.fields['webWidthCm']!, 'جان وال‌پست');
      final flangeCm = _read(item.fields['flangeWidthCm']!, 'بال وال‌پست');
      values['widthMm'] = (webCm + 2 * flangeCm) * 10;
    }
    if (item.productId == 'channel' && !useExcel && !useTable) {
      values['kgPerMetre'] =
          _read(item.fields['manualKgm']!, 'وزن مرجع هر متر ناودانی');
    }
    final qty = _read(item.count, 'تعداد');
    if (qty <= 0 || qty != qty.roundToDouble()) {
      throw const FormatException('تعداد هر ردیف باید عدد صحیح و مثبت باشد.');
    }
    double? overrideKgm;
    double? overrideKgPiece;
    double? overrideArea;
    if (useExcel) {
      overrideKgm = excelSelected.kgPerMetre;
      final selectedLength =
          values['pieceLengthM'] ?? excelSelected.defaultPieceLengthM;
      final isWorkbookLengthChange = selectedLength != null &&
          excelSelected.defaultPieceLengthM != null &&
          (selectedLength - excelSelected.defaultPieceLengthM!).abs() > 1e-9;
      overrideKgPiece = isWorkbookLengthChange && overrideKgm != null
          ? null
          : excelSelected.kgPerPiece;
      overrideArea = excelSelected.areaPerPieceM2;
    } else if (item.useTable && selected != null) {
      overrideKgm = selected.kgPerMetre;
      overrideKgPiece = selected.kgPerPiece;
      overrideArea = selected.areaPerPieceM2;
      if (overrideKgm == null && overrideKgPiece == null) {
        throw const FormatException('برای این ردیف وزن مرجع جدول موجود نیست.');
      }
    } else if (item.productId == 'channel') {
      overrideKgm = values['kgPerMetre'];
    } else if (item.productId == 'rebar') {
      // The workbook's stated standard is 0.00617 × diameter², not the
      // exact circular-area formula. Match that convention in quick/manual mode.
      overrideKgm = 0.00617 * values['diameterMm']! * values['diameterMm']!;
    }

    var result = ProductConverter.convert(
      productId: item.productId,
      fields: values,
      density: 7850,
      inputUnit: 'piece',
      inputValue: qty,
      overrideKgPerMetre: overrideKgm,
      overrideKgPerPiece: overrideKgPiece,
      overrideAreaPerPiece: overrideArea,
    );

    if (item.productId == 'cut_plate') {
      // First calculate it exactly like a rectangular sheet, then halve both
      // the sheet mass and area for the triangular gusset.
      final kgPerTriangle = result.kgPerPiece / 2.0;
      final areaPerTriangle = result.areaPerPiece / 2.0;
      result = ProductConversionResult(
        spec: result.spec,
        density: result.density,
        kgPerMetre: 0,
        kgPerPiece: kgPerTriangle,
        kgPerBundle: kgPerTriangle * result.piecesPerBundle,
        areaPerPiece: areaPerTriangle,
        piecesPerBundle: result.piecesPerBundle,
        pieceLengthM: 0,
        totalKg: kgPerTriangle * qty,
        totalTon: kgPerTriangle * qty / 1000,
        totalMetres: 0,
        totalAreaM2: areaPerTriangle * qty,
        totalPieces: qty,
        totalBundles: qty / result.piecesPerBundle,
      );
    }

    var formula = _formulaDescription(item);
    if (useExcel) {
      formula +=
          '\n\nمرجع اکسل (جدا از وزن نظری هندسی): ${excelSelected.label}. ${excelSelected.sourceNote}';
    } else if (item.useTable && selected != null) {
      formula += '\n\nمرجع جدول: ${selected.label}';
    }

    if (item.productId == 'ghameh') {
      final threadLengthCm = _normaliseDimension(
        item,
        'threadLengthCm',
        _read(item.threadLength, 'طول رزوه'),
      );
      final threadLengthMm = threadLengthCm * 10.0;
      final boltLengthMm = values['pieceLengthM']! * 1000.0;
      if (threadLengthMm > boltLengthMm + 1e-8) {
        throw const FormatException(
            'طول رزوه نمی‌تواند از طول کل بلت بیشتر باشد.');
      }
      final lossKg = ProductConverter.metricThreadRemovalKg(
        nominalDiameterMm: values['diameterMm']!,
        threadLengthMm: threadLengthMm,
        density: 7850,
      );
      final adjustedKgPerPiece = result.kgPerPiece - lossKg;
      if (adjustedKgPerPiece <= 0) {
        throw const FormatException('کاهش رزوه از وزن بدنه بیشتر شده است.');
      }
      result = ProductConversionResult(
        spec: result.spec,
        density: result.density,
        kgPerMetre: adjustedKgPerPiece / result.pieceLengthM,
        kgPerPiece: adjustedKgPerPiece,
        kgPerBundle: adjustedKgPerPiece * result.piecesPerBundle,
        areaPerPiece: result.areaPerPiece,
        piecesPerBundle: result.piecesPerBundle,
        pieceLengthM: result.pieceLengthM,
        totalKg: adjustedKgPerPiece * qty,
        totalTon: adjustedKgPerPiece * qty / 1000.0,
        totalMetres: result.totalMetres,
        totalAreaM2: result.totalAreaM2,
        totalPieces: result.totalPieces,
        totalBundles: result.totalBundles,
        kgPerCut: result.kgPerCut,
        totalCuts: result.totalCuts,
        cutAllocation: result.cutAllocation,
      );
      formula =
          'کسر تقریبی رزوه متریک برشی: ${fmt(threadLengthMm / 10, decimals: 2)} cm، '
          'حدود ${fmt(lossKg * 1000, decimals: 2)} گرم از هر بلت. '
          'فرض: گام رزوه متریک درشت و کاهش از قطر اسمی تا ریشه؛ رزوه رول‌شده وزن مشابه بدنه دارد.';
    }

    final unitPrice = _read(item.pricePerKg, 'قیمت هر کیلو', emptyValue: 0);
    if (unitPrice < 0) {
      throw const FormatException('قیمت پایه نمی‌تواند منفی باشد.');
    }
    final services = <OrderServiceInput>[];
    for (final service in item.services) {
      final rate = _read(service.rate, 'نرخ خدمت', emptyValue: 0);
      if (rate < 0) {
        throw FormatException(
            'نرخ خدمت «${service.name.text}» نمی‌تواند منفی باشد.');
      }
      final manualQty = service.unit == 'manual'
          ? _read(service.quantity, 'مقدار خدمت')
          : null;
      services.add(OrderServiceInput(
        name: service.name.text,
        unit: service.unit,
        manualQuantity: manualQty,
        unitPrice: rate,
      ));
    }
    String? workbookComparison;
    final reference = item.excelPreset;
    if (!useExcel && reference != null) {
      const nonGeometryKeys = {
        'kgPerMetre',
        'kgPerPiece',
        'areaPerPieceM2',
        'piecesPerBundle',
      };
      final comparable = reference.fieldValues.entries
          .where((entry) => !nonGeometryKeys.contains(entry.key))
          .toList();
      var sameInputs = comparable.isNotEmpty &&
          comparable.every((entry) {
            final entered = values[entry.key];
            return entered != null && (entered - entry.value).abs() < 1e-6;
          });
      if (sameInputs &&
          (item.productId == 'channel' ||
              item.productId == 'beam' ||
              item.productId == 'hbeam')) {
        sameInputs =
            (result.kgPerMetre - (reference.kgPerMetre ?? 0)).abs() < 1e-6;
      }
      if (!sameInputs && comparable.isEmpty) {
        sameInputs = (reference.kgPerMetre != null &&
                (result.kgPerMetre - reference.kgPerMetre!).abs() < 1e-6) ||
            (reference.kgPerPiece != null &&
                (result.kgPerPiece - reference.kgPerPiece!).abs() < 1e-6);
      }
      if (sameInputs) {
        final referenceKg = reference.kgPerPiece ??
            (reference.kgPerMetre ?? 0) *
                (values['pieceLengthM'] ?? reference.defaultPieceLengthM ?? 1);
        final difference = result.kgPerPiece - referenceKg;
        final market = reference.id.startsWith('market:');
        workbookComparison =
            'مقایسه با ردیف اکسل «${reference.label}»: مرجع ${fmt(referenceKg, decimals: 3)} kg/شاخه، فرمول دستی ${fmt(result.kgPerPiece, decimals: 3)} kg/شاخه؛ اختلاف ${difference >= 0 ? '+' : ''}${fmt(difference, decimals: 3)} kg. '
            '${market ? 'این ردیف وزن منتشرشدهٔ بازار/کارخانه است و اختلاف با وزن نظری طبیعی است.' : 'اختلاف جزئی می‌تواند از گردکردن وزن مرجع در workbook باشد.'}';
      }
    }

    final hasCostInputs = unitPrice > 0 || item.services.isNotEmpty;
    final cost = hasCostInputs
        ? ProductConverter.calculateOrderCost(
            conversion: result,
            basePriceUnit: 'kg',
            baseUnitPrice: unitPrice,
            services: services,
          )
        : null;
    return _QuickItemEvaluation(result, cost, formula, workbookComparison);
  }

  List<MarketPresetItem> _presetsFor(_QuickItemDraft item) => item.presets;

  void _addService(_QuickItemDraft item, String name, String unit) {
    setState(() => item.services.add(_QuickServiceDraft(name, unit)));
  }

  Widget _numberField(String label, TextEditingController controller,
          {String? helper}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, helperText: helper),
          onChanged: (_) => setState(() {}),
        ),
      );

  Widget _dimensionField(
    _QuickItemDraft item,
    String key,
    String label,
    TextEditingController controller,
  ) {
    const units = <String, String>{
      'mm': 'میلی‌متر',
      'cm': 'سانتی‌متر',
      'm': 'متر',
    };
    final cleanLabel = label
        .replaceFirst(RegExp(r'\s*\((?:میلی‌متر|متر|سانتی‌متر)[^)]*\)'), '')
        .trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(children: [
        Expanded(
          child: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: cleanLabel),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 104,
          child: DropdownButtonFormField<String>(
            value: item.dimensionUnits[key] ?? _canonicalDimensionUnit(key),
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'واحد'),
            items: units.entries
                .map((entry) => DropdownMenuItem<String>(
                      value: entry.key,
                      child: Text(entry.value, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (unit) {
              if (unit != null) {
                setState(() => item.dimensionUnits[key] = unit);
              }
            },
          ),
        ),
      ]),
    );
  }

  Widget _select<T>({
    required String label,
    required T value,
    required Map<T, String> options,
    required ValueChanged<T> onChanged,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: DropdownButtonFormField<T>(
          value: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: options.entries
              .map((e) => DropdownMenuItem<T>(
                  value: e.key,
                  child: Text(e.value,
                      maxLines: 2, overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      );

  bool _usesBranchLengthChoice(_QuickItemDraft item) => const {
        'angle',
        'beam',
        'channel',
        'hbeam',
        'wallpost',
        'rebar',
        'rhs',
        'tee'
      }.contains(item.productId);

  double _workbookWeightForLength(QuickCalculatorExcelPreset p) {
    final selectedLength = p.defaultPieceLengthM;
    if (selectedLength == null) return p.kgPerPiece ?? 0;
    return p.kgPerPiece ?? (p.kgPerMetre ?? 0) * selectedLength;
  }

  String _excelOptionLabel(_QuickItemDraft item, QuickCalculatorExcelPreset p) {
    String n(double? value, {int decimals = 2}) =>
        value == null ? '—' : fmt(value, decimals: decimals);
    final values = p.fieldValues;
    final kg = _workbookWeightForLength(p);
    switch (item.productId) {
      case 'plate':
        final kind = p.label.split(' — ').first.replaceAll('*', '').trim();
        return '$kind؛ ضخامت ${n(values['thicknessMm'])} میلی‌متر؛ '
            '${n((values['widthMm'] ?? 0) / 10)} در '
            '${n((values['pieceLengthM'] ?? 0) * 100)} سانتی‌متر؛ '
            '${n(p.kgPerPiece, decimals: 3)} کیلوگرم';
      case 'channel':
        final parts = p.id.split(':');
        final series = parts.length > 1 ? parts[1] : '';
        final kind = switch (series) {
          'upn' => 'استاندارد، یو پی ان',
          'upe' => 'استاندارد، یو پی ای',
          'iran_light' => 'سبک',
          'iran_heavy' => 'سنگین',
          _ => 'ناودانی',
        };
        return '$kind؛ ارتفاع ${n(parts.length > 2 ? double.tryParse(parts[2]) : null, decimals: 0)} میلی‌متر؛ '
            '${n(p.defaultPieceLengthM)} متر؛ ${n(kg, decimals: 3)} کیلوگرم';
      case 'rebar':
        final grade = p.label
            .split(' — ')
            .first
            .replaceAll('A1', 'گرید یک')
            .replaceAll('A2', 'گرید دو')
            .replaceAll('A3', 'گرید سه');
        return '$grade؛ قطر '
            '${n(values['diameterMm'], decimals: 0)} میلی‌متر؛ '
            'وزن شاخه ۱۲ متری ${n(p.kgPerPiece, decimals: 3)} کیلوگرم';
      case 'angle':
        final a = values['leg1Mm'];
        final b = values['leg2Mm'];
        final kind = a == b ? 'بال مساوی' : 'بال نامساوی';
        return '$kind؛ ${n(a, decimals: 0)} در ${n(b, decimals: 0)} در '
            '${n(values['thicknessMm'], decimals: 1)} میلی‌متر؛ '
            '${n(p.defaultPieceLengthM)} متر؛ ${n(kg, decimals: 3)} کیلوگرم';
      case 'beam':
      case 'hbeam':
        final size = RegExp(r'(?:IPE|INP|HEA|HEB|HEM)\s*([۰-۹0-9]+)')
                .firstMatch(p.label)
                ?.group(1) ??
            p.id.split(':').last;
        final series = RegExp(r'\b(IPE|INP|HEA|HEB|HEM)\b')
                .firstMatch(p.label)
                ?.group(1) ??
            '';
        final persianSeries = switch (series) {
          'IPE' => 'آی‌پی‌ای',
          'INP' => 'آی‌ان‌پی',
          'HEA' => 'هاش سبک',
          'HEB' => 'هاش سنگین',
          'HEM' => 'هاش فوق‌سنگین',
          _ => 'تیرآهن',
        };
        final maker = p.manufacturer == null ? '' : '؛ ${p.manufacturer}';
        return '$persianSeries؛ سایز $size؛ وزن مرجع '
            '${n(kg, decimals: 3)} کیلوگرم$maker';
      case 'wallpost':
        final parts = p.id.split(':');
        double? at(int index) =>
            parts.length > index ? double.tryParse(parts[index]) : null;
        return 'جان ${n((at(1) ?? 0) / 10)}، بال '
            '${n((at(2) ?? 0) / 10)}، ضخامت ${n(at(4))} میلی‌متر؛ '
            'طول ${n((at(3) ?? 0) / 10)} سانتی‌متر';
      case 'stud':
        return 'قطر ${n(values['diameterMm'], decimals: 0)} میلی‌متر؛ '
            'طول ${n(values['lengthMm'], decimals: 0)} میلی‌متر؛ '
            'وزن هر عدد ${n(p.kgPerPiece, decimals: 3)} کیلوگرم';
      case 'rhs':
        final parts = p.id.split(':');
        final type = parts.length > 1
            ? (parts[1] == 'square' ? 'مربع' : 'مستطیل')
            : 'قوطی';
        return '$type؛ ${n(values['heightMm'], decimals: 0)} در '
            '${n(values['widthMm'], decimals: 0)} در '
            '${n(values['thicknessMm'], decimals: 2)} میلی‌متر؛ '
            '${n(p.defaultPieceLengthM)} متر؛ ${n(kg, decimals: 3)} کیلوگرم';
      case 'tee':
        final edge = p.label.split(' — ').first;
        final teeNumber = p.id.split(':').last.replaceFirst('T', '');
        return '$edge؛ نمره $teeNumber؛ '
            '${n(p.defaultPieceLengthM)} متر؛ ${n(kg, decimals: 3)} کیلوگرم';
      default:
        return p.label;
    }
  }

  List<MapEntry<String, String>> _excelDetailRows(
      _QuickItemDraft item, QuickCalculatorExcelPreset p) {
    String n(double? value, {int decimals = 2}) =>
        value == null ? '—' : fmt(value, decimals: decimals);
    String cm(double? mm, {int decimals = 2}) =>
        n(mm == null ? null : mm / 10, decimals: decimals);
    final values = p.fieldValues;
    final editableLength = _usesBranchLengthChoice(item);
    final enteredLength = number(item.fields['pieceLengthM']?.text ?? '');
    final length = editableLength
        ? enteredLength == null
            ? null
            : _normaliseDimension(item, 'pieceLengthM', enteredLength)
        : p.defaultPieceLengthM;
    final weight = editableLength
        ? (length == null
            ? null
            : p.kgPerMetre != null && p.defaultPieceLengthM == length
                ? p.kgPerPiece
                : (p.kgPerMetre ?? 0) * length)
        : p.kgPerPiece;
    final weightText = '${n(weight, decimals: 3)} کیلوگرم';
    switch (item.productId) {
      case 'plate':
        return [
          MapEntry(
              'نوع', p.label.split(' — ').first.replaceAll('*', '').trim()),
          MapEntry('ضخامت', '${n(values['thicknessMm'])} میلی‌متر'),
          MapEntry(
              'طول', '${n((values['pieceLengthM'] ?? 0) * 100)} سانتی‌متر'),
          MapEntry('عرض', '${cm(values['widthMm'])} سانتی‌متر'),
          MapEntry('وزن کل هر برگ', weightText),
        ];
      case 'channel':
        final parts = p.id.split(':');
        final series = parts.length > 1 ? parts[1] : '';
        final kind = switch (series) {
          'upn' => 'استاندارد (یو پی ان)',
          'upe' => 'استاندارد (یو پی ای)',
          'iran_light' => 'سبک',
          'iran_heavy' => 'سنگین',
          _ => 'ناودانی',
        };
        return [
          MapEntry('نوع', kind),
          MapEntry('سبک، سنگین یا استاندارد', kind),
          MapEntry('وزن کل شاخه', weightText),
          MapEntry(
              'اندازه',
              n(parts.length > 2 ? double.tryParse(parts[2]) : null,
                  decimals: 0)),
          MapEntry('ارتفاع',
              '${n(((parts.length > 2 ? double.tryParse(parts[2]) : null) ?? 0) / 1000, decimals: 3)} متر'),
          MapEntry('طول شاخه', '${n(length)} متر'),
        ];
      case 'rebar':
        return [
          MapEntry(
              'نوع',
              p.label
                  .split(' — ')
                  .first
                  .replaceAll('A1', 'گرید یک')
                  .replaceAll('A2', 'گرید دو')
                  .replaceAll('A3', 'گرید سه')),
          MapEntry('قطر', '${n(values['diameterMm'], decimals: 0)} میلی‌متر'),
          MapEntry('طول شاخه', '${n(length)} متر'),
          MapEntry('وزن کل شاخه', weightText),
          MapEntry('وزن شاخهٔ ۶ متری',
              '${n((p.kgPerMetre ?? 0) * 6, decimals: 3)} کیلوگرم'),
          MapEntry('وزن شاخهٔ ۱۲ متری',
              '${n((p.kgPerMetre ?? 0) * 12, decimals: 3)} کیلوگرم'),
        ];
      case 'angle':
        final first = values['leg1Mm'];
        final second = values['leg2Mm'];
        final equal = first == second;
        return [
          MapEntry('نوع بال', equal ? 'مساوی' : 'نامساوی'),
          MapEntry('اندازه',
              '${n(first, decimals: 0)} × ${n(second, decimals: 0)} × ${n(values['thicknessMm'], decimals: 1)} میلی‌متر'),
          MapEntry(equal ? 'طول یک بال' : 'طول بال ۱',
              '${n(first, decimals: 0)} میلی‌متر'),
          if (!equal)
            MapEntry('طول بال ۲', '${n(second, decimals: 0)} میلی‌متر'),
          MapEntry('طول شاخه', '${n(length)} متر'),
          MapEntry('وزن کل شاخه', weightText),
        ];
      case 'beam':
      case 'hbeam':
        final size = RegExp(r'(?:IPE|INP|HEA|HEB|HEM)\s*([۰-۹0-9]+)')
                .firstMatch(p.label)
                ?.group(1) ??
            p.id.split(':').last;
        final statedHeight =
            RegExp(r'سایز\s*([۰-۹0-9]+)\s*mm').firstMatch(p.label)?.group(1);
        final height =
            statedHeight ?? fmt((number(size) ?? 0) * 10, decimals: 0);
        final series = RegExp(r'\b(IPE|INP|HEA|HEB|HEM)\b')
                .firstMatch(p.label)
                ?.group(1) ??
            '';
        final type = switch (series) {
          'IPE' => 'آی‌پی‌ای',
          'INP' => 'آی‌ان‌پی',
          'HEA' => 'هاش سبک',
          'HEB' => 'هاش سنگین',
          'HEM' => 'هاش فوق‌سنگین',
          _ => item.productId == 'hbeam' ? 'هاش' : 'تیرآهن',
        };
        return [
          MapEntry('کارخانه', p.manufacturer ?? 'در ردیف کاربرگ ثبت نشده'),
          MapEntry('نوع', type),
          MapEntry('سایز', size),
          MapEntry('ارتفاع', '$height میلی‌متر'),
          MapEntry('طول شاخه', '${n(length)} متر'),
          MapEntry('وزن کل شاخه', weightText),
        ];
      case 'wallpost':
        final parts = p.id.split(':');
        double? at(int index) =>
            parts.length > index ? double.tryParse(parts[index]) : null;
        return [
          MapEntry('نوع', p.label.split(' — ').first),
          const MapEntry('جنس', 'در کاربرگ ثبت نشده'),
          MapEntry('جان', '${cm(at(1))} سانتی‌متر'),
          MapEntry('بال', '${cm(at(2))} سانتی‌متر'),
          MapEntry(
              'طول', '${n(enteredLength ?? ((at(3) ?? 0) / 10))} سانتی‌متر'),
          MapEntry('ضخامت', '${n(at(4))} میلی‌متر'),
          MapEntry('وزن کل', weightText),
        ];
      case 'stud':
        return [
          const MapEntry('نوع', 'گل‌میخ'),
          MapEntry('قطر', '${n(values['diameterMm'], decimals: 0)} میلی‌متر'),
          MapEntry('طول', '${n(values['lengthMm'], decimals: 0)} میلی‌متر'),
          MapEntry('وزن کل هر عدد', weightText),
        ];
      case 'rhs':
        final parts = p.id.split(':');
        final type = parts.length > 1
            ? (parts[1] == 'square' ? 'مربع' : 'مستطیل')
            : 'قوطی';
        return [
          MapEntry('نوع', type),
          MapEntry('ارتفاع', '${n(values['heightMm'], decimals: 0)} میلی‌متر'),
          MapEntry('عرض', '${n(values['widthMm'], decimals: 0)} میلی‌متر'),
          MapEntry(
              'ضخامت', '${n(values['thicknessMm'], decimals: 2)} میلی‌متر'),
          MapEntry('طول شاخه', '${n(length)} متر'),
          MapEntry('وزن کل شاخه', weightText),
        ];
      case 'tee':
        return [
          MapEntry('نوع لبه', p.label.split(' — ').first),
          MapEntry('شمارهٔ سپری', p.id.split(':').last.replaceFirst('T', '')),
          MapEntry('طول شاخه', '${n(length)} متر'),
          MapEntry('وزن شاخه', weightText),
        ];
      default:
        return [MapEntry('ردیف', _excelOptionLabel(item, p))];
    }
  }

  Widget _excelDetailsCard(
          _QuickItemDraft item, QuickCalculatorExcelPreset p) =>
      Card(
        color: const Color(0xfff3f8f8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.workbookOnly
                    ? 'مقادیر ردیف انتخاب‌شده'
                    : 'مقادیر کاربرگ اکسل',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 7),
              for (final row in _excelDetailRows(item, p))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 4,
                        child:
                            Text(row.key, style: const TextStyle(fontSize: 13)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 5,
                        child: Text(row.value,
                            textAlign: TextAlign.start,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );

  void _restoreManualSheetDefaults(_QuickItemDraft item) {
    if (item.productId != 'plate') return;
    item.fields['thicknessMm']!.text = '۲';
    item.fields['widthMm']!.text = '۱۰۰';
    item.fields['pieceLengthM']!.text = '۲۰۰';
    item.dimensionUnits['widthMm'] = 'cm';
    item.dimensionUnits['pieceLengthM'] = 'cm';
  }

  void _applyExcelPreset(
      _QuickItemDraft item, QuickCalculatorExcelPreset? preset) {
    if (preset == null) return;
    for (final entry in preset.fieldValues.entries) {
      final ctl = item.fields[entry.key];
      if (ctl != null) ctl.text = fmt(entry.value, decimals: 3);
      if (_isQuickDimension(entry.key)) {
        item.dimensionUnits[entry.key] = _canonicalDimensionUnit(entry.key);
      }
    }
    final length = preset.defaultPieceLengthM;
    if (length != null && item.fields['pieceLengthM'] != null) {
      item.fields['pieceLengthM']!.text = fmt(length, decimals: 3);
    }
    if (item.productId == 'channel' && item.fields['manualKgm'] != null) {
      item.fields['manualKgm']!.text = fmt(preset.kgPerMetre ?? 0, decimals: 4);
    }
    if (item.productId == 'plate') {
      final widthMm = preset.fieldValues['widthMm'];
      final lengthM = preset.fieldValues['pieceLengthM'];
      if (widthMm != null) {
        item.fields['widthMm']!.text = fmt(widthMm / 10, decimals: 2);
        item.dimensionUnits['widthMm'] = 'cm';
      }
      if (lengthM != null) {
        item.fields['pieceLengthM']!.text = fmt(lengthM * 100, decimals: 2);
        item.dimensionUnits['pieceLengthM'] = 'cm';
      }
    }
    if (item.productId == 'wallpost') {
      final idParts = preset.id.split(':');
      if (idParts.length >= 5) {
        item.fields['webWidthCm']!.text =
            fmt((double.tryParse(idParts[1]) ?? 0) / 10, decimals: 2);
        item.fields['flangeWidthCm']!.text =
            fmt((double.tryParse(idParts[2]) ?? 0) / 10, decimals: 2);
      }
      if (length != null) {
        item.fields['pieceLengthM']!.text = fmt(length, decimals: 3);
        item.dimensionUnits['pieceLengthM'] = 'm';
      }
    }
  }

  Widget _workbookRowPicker(
      _QuickItemDraft item, QuickCalculatorExcelPreset chosen) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          minimumSize: const Size(0, 42),
        ),
        icon: const Icon(Icons.search, size: 18),
        label: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('ردیف کاربرگ',
                style: TextStyle(fontSize: 10, color: muted)),
            Text(
              _excelOptionLabel(item, chosen),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.start,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        onPressed: () async {
          var query = '';
          final id = await showDialog<String>(
            context: context,
            builder: (dialogContext) => StatefulBuilder(
              builder: (dialogContext, setDialogState) {
                final matches = item.visibleExcelPresets.where((preset) {
                  return query.isEmpty ||
                      _excelOptionLabel(item, preset)
                          .toLowerCase()
                          .contains(query);
                }).toList(growable: false);
                return Dialog(
                  child: SizedBox(
                    width: MediaQuery.sizeOf(dialogContext).width * 0.9,
                    height: MediaQuery.sizeOf(dialogContext).height * 0.65,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                          child: Row(children: [
                            const Expanded(
                              child: Text('انتخاب از کاربرگ',
                                  style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold)),
                            ),
                            IconButton(
                              tooltip: 'بستن',
                              onPressed: () => Navigator.pop(dialogContext),
                              icon: const Icon(Icons.close),
                            ),
                          ]),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: TextField(
                            autofocus: true,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              labelText: 'جست‌وجوی نوع، اندازه یا کارخانه',
                              isDense: true,
                            ),
                            onChanged: (value) => setDialogState(() {
                              query = value.trim().toLowerCase();
                            }),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                                'تعداد نتیجه: ${fmt(matches.length, decimals: 0)}',
                                style: const TextStyle(
                                    fontSize: 11, color: muted)),
                          ),
                        ),
                        Expanded(
                          child: matches.isEmpty
                              ? const Center(child: Text('موردی پیدا نشد'))
                              : ListView.builder(
                                  itemCount: matches.length,
                                  itemBuilder: (context, index) {
                                    final preset = matches[index];
                                    return ListTile(
                                      dense: true,
                                      visualDensity: VisualDensity.compact,
                                      title: Text(
                                        _excelOptionLabel(item, preset),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      onTap: () => Navigator.pop(
                                          dialogContext, preset.id),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
          if (id != null && mounted) {
            setState(() {
              item.excelPresetId = id;
              _applyExcelPreset(item, item.excelPreset);
            });
          }
        },
      ),
    );
  }

  Widget _excelCatalogControls(_QuickItemDraft item) {
    final options = item.excelPresets;
    if (options.isEmpty) return const SizedBox.shrink();
    final chosen = item.excelPreset;
    final children = <Widget>[];
    if (widget.workbookOnly && item.productId == 'plate') {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment<bool>(value: true, label: Text('کاربرگ')),
            ButtonSegment<bool>(value: false, label: Text('ورودی دستی')),
          ],
          selected: {item.useExcelCatalog},
          onSelectionChanged: (values) => setState(() {
            item.useExcelCatalog = values.first;
            if (item.useExcelCatalog) {
              _applyExcelPreset(item, item.excelPreset);
            } else {
              _restoreManualSheetDefaults(item);
            }
          }),
        ),
      ));
    }
    if (!widget.workbookOnly) {
      children.add(SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('استفاده از داده‌های کاربرگ اکسل'),
        subtitle:
            const Text('وزن و مقادیر ردیف انتخاب‌شده از کاربرگ خوانده می‌شود.'),
        value: item.useExcelCatalog,
        onChanged: (value) => setState(() {
          item.useExcelCatalog = value;
          if (value) {
            item.useTable = false;
            _applyExcelPreset(item, item.excelPreset);
          }
        }),
      ));
    }
    if (item.useExcelCatalog && chosen != null) {
      if ((item.productId == 'beam' || item.productId == 'hbeam') &&
          item.excelFactories.isNotEmpty) {
        children.add(_select<String>(
          label: 'کارخانه',
          value: item.excelFactoryFilter ?? '__all__',
          options: {
            '__all__': 'همهٔ کارخانه‌ها و ردیف‌های استاندارد',
            for (final factory in item.excelFactories) factory: factory,
          },
          onChanged: (factory) => setState(() {
            item.excelFactoryFilter = factory == '__all__' ? null : factory;
            item.excelPresetId = item.visibleExcelPresets.firstOrNull?.id;
            _applyExcelPreset(item, item.excelPreset);
          }),
        ));
      }
      if (widget.workbookOnly) {
        children.add(_workbookRowPicker(item, chosen));
      } else {
        children.add(_select<String>(
          label: 'انتخاب ردیف از کاربرگ',
          value: chosen.id,
          options: {
            for (final p in item.visibleExcelPresets)
              p.id: _excelOptionLabel(item, p),
          },
          onChanged: (id) => setState(() {
            item.excelPresetId = id;
            _applyExcelPreset(item, item.excelPreset);
          }),
        ));
      }
      children.add(_excelDetailsCard(item, chosen));
      if (!widget.workbookOnly) {
        children.add(infoBox('منبع داده', chosen.sourceNote));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _presetControls(_QuickItemDraft item) {
    final group = item.presetGroup;
    if (group == null || group.lightItems.isEmpty) {
      return const SizedBox.shrink();
    }
    final options = _presetsFor(item);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (group.hasLightHeavy)
        SegmentedButton<bool>(
          segments: [
            ButtonSegment<bool>(value: false, label: Text(group.lightLabel)),
            ButtonSegment<bool>(value: true, label: Text(group.heavyLabel)),
          ],
          selected: {item.heavy},
          onSelectionChanged: (v) => setState(() {
            item.heavy = v.first;
            item.presetId = item.presets.any((p) => p.id == item.presetId)
                ? item.presetId
                : item._preferredPresetId(item.presets);
          }),
        ),
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('استفاده از وزن مرجع جدول'),
        subtitle: Text(group.variantLabel),
        value: item.useTable,
        onChanged: (v) => setState(() => item.useTable = v),
      ),
      if (item.useTable && options.isNotEmpty)
        _select<String>(
          label: 'سایز / ردیف جدول',
          value: options.any((p) => p.id == item.presetId)
              ? item.presetId!
              : options.first.id,
          options: {for (final p in options) p.id: p.label},
          onChanged: (v) => setState(() => item.presetId = v),
        ),
      if (item.useTable && group.lightHeavyReason.isNotEmpty)
        infoBox('تفاوت جدول‌ها', group.lightHeavyReason),
    ]);
  }

  void _changeItemProduct(_QuickItemDraft item, String productId) {
    item.changeProduct(productId);
    if (widget.workbookOnly) {
      item.useTable = false;
      item.useExcelCatalog = productId != 'cut_plate';
      if (item.useExcelCatalog) {
        _applyExcelPreset(item, item.excelPreset);
      }
    }
  }

  Widget _workbookProductPicker(_QuickItemDraft item) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          spacing: 4,
          runSpacing: 1,
          children: _workbookProducts.entries.map((entry) {
            final selected = item.productId == entry.key;
            return ChoiceChip(
              label: Text(entry.value,
                  style: const TextStyle(fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              selected: selected,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              labelPadding: const EdgeInsets.symmetric(horizontal: 3),
              onSelected: (value) {
                if (value && !selected) {
                  setState(() => _changeItemProduct(item, entry.key));
                }
              },
            );
          }).toList(),
        ),
      );

  Widget _itemCard(_QuickItemDraft item, int index) {
    _QuickItemEvaluation? evaluation;
    String? error;
    try {
      evaluation = _evaluate(item);
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'ورودی این ردیف کامل یا معتبر نیست.';
    }

    final usesExcelPreset =
        item.useExcelCatalog && item.excelPreset != null && !item.manualChanges;
    final usesPreset =
        (item.useTable && item.preset != null) || usesExcelPreset;
    final fieldsToShow = item.spec.fields.where((f) {
      if ((widget.workbookOnly &&
              item.useExcelCatalog &&
              !item.manualChanges) ||
          usesExcelPreset) {
        return false;
      }
      if (item.manualChanges) {
        return !(widget.workbookOnly &&
                _usesBranchLengthChoice(item) &&
                f.key == 'pieceLengthM') &&
            !(item.productId == 'ghameh' && f.key == 'accessoriesKg');
      }
      if (item.productId == 'channel') {
        return f.key == 'pieceLengthM';
      }
      if (item.productId == 'wallpost' && f.key == 'widthMm') return false;
      if (f.key == 'piecesPerBundle' ||
          (item.productId == 'ghameh' && f.key == 'accessoriesKg')) {
        return false;
      }
      if (usesPreset && item.spec.hasMetres) return f.key == 'pieceLengthM';
      if (usesPreset && item.productId == 'stud') return false;
      return true;
    }).toList();

    return Card(
      margin: EdgeInsets.only(bottom: widget.workbookOnly ? 8 : 14),
      child: Padding(
        padding: EdgeInsets.all(widget.workbookOnly ? 10 : 16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
                radius: widget.workbookOnly ? 12 : 15,
                child: Text(fmt(index + 1))),
            const SizedBox(width: 7),
            Expanded(
                child: Text(
                    widget.workbookOnly ? 'کالای انتخاب‌شده' : 'قلم فولادی',
                    style: const TextStyle(fontWeight: FontWeight.bold))),
            if (_items.length > 1)
              IconButton(
                tooltip: 'حذف قلم',
                onPressed: () => setState(() {
                  _items.remove(item);
                  item.dispose();
                }),
                icon: const Icon(Icons.delete_outline),
              ),
          ]),
          if (widget.workbookOnly)
            _workbookProductPicker(item)
          else
            _select<String>(
              label: 'نوع کالا',
              value: item.productId,
              options: _visibleProducts,
              onChanged: (v) => setState(() => _changeItemProduct(item, v)),
            ),
          if (!widget.workbookOnly && item.presetGroup != null)
            _presetControls(item),
          _excelCatalogControls(item),
          if (widget.manualEditMode)
            SwitchListTile(
              key: const ValueKey('workbook-manual-changes'),
              contentPadding: EdgeInsets.zero,
              title: const Text('تغییرات دستی'),
              subtitle: const Text(
                  'مقادیر ردیف انتخاب‌شده را ویرایش کنید؛ وزن با همین مقادیر دوباره محاسبه می‌شود.'),
              value: item.manualChanges,
              onChanged: (enabled) => setState(() {
                item.manualChanges = enabled;
                if (enabled) item.useTable = false;
                if (!enabled) _applyExcelPreset(item, item.excelPreset);
              }),
            ),
          if (widget.workbookOnly && _usesBranchLengthChoice(item))
            _dimensionField(
              item,
              'pieceLengthM',
              item.productId == 'wallpost'
                  ? 'طول دلخواه وال‌پست'
                  : 'طول دلخواه شاخه',
              item.fields['pieceLengthM']!,
            ),
          if (!widget.workbookOnly && item.productId == 'ghameh')
            infoBox('فرض محاسبه بلت',
                'مشخصات بدنه مانند میلگرد است. طول رزوه را جداگانه وارد کنید؛ کاهش تقریبی برای رزوه متریک برشی از قطر اسمی تا ریشه محاسبه می‌شود. در رزوه رول‌شده این کسر تقریباً اعمال نمی‌شود.'),
          if (!widget.workbookOnly && item.productId == 'wallpost')
            infoBox('فرض مقطع وال‌پست',
                'این محاسبه برای ورق خم‌شده است و عرض بازشده (مجموع جان و بال‌ها) را می‌خواهد؛ برای U/قوطی، مقطع واقعی یا وزن هر متر را وارد کنید.'),
          if (item.productId == 'cut_plate')
            infoBox('قاعده محاسبه',
                'ابعاد را مثل یک ورق مستطیلی وارد کنید؛ وزن ورق کامل با همان روش محاسبه و سپس بر ۲ تقسیم می‌شود.'),
          if (!widget.workbookOnly &&
              item.productId == 'angle' &&
              !usesExcelPreset)
            infoBox(
              'نوع نبشی',
              number(item.fields['leg1Mm']!.text) ==
                      number(item.fields['leg2Mm']!.text)
                  ? 'بال مساوی'
                  : 'بال نامساوی',
            ),
          for (final f in fieldsToShow)
            if (_isQuickDimension(f.key))
              _dimensionField(
                item,
                f.key,
                (item.productId == 'plate' || item.productId == 'cut_plate') &&
                        f.key == 'widthMm'
                    ? (item.productId == 'cut_plate'
                        ? 'عرض مستطیل مبنا'
                        : 'عرض شیت')
                    : item.productId == 'cut_plate' && f.key == 'lengthMm'
                        ? 'طول مستطیل مبنا'
                        : item.productId == 'plate' && f.key == 'pieceLengthM'
                            ? 'طول شیت'
                            : f.label,
                item.fields[f.key]!,
              )
            else
              _numberField(f.label, item.fields[f.key]!),
          if (item.productId == 'channel' && !usesExcelPreset && !item.useTable)
            _numberField(
              'وزن مرجع هر متر ناودانی (kg/m)',
              item.fields['manualKgm']!,
              helper:
                  'از جدول همان استاندارد/کارخانه وارد کنید؛ ارتفاع تنها وزن را تعیین نمی‌کند.',
            ),
          if (item.productId == 'wallpost' &&
              !usesExcelPreset &&
              !item.manualChanges) ...[
            _numberField('جان وال‌پست (cm)', item.fields['webWidthCm']!),
            _numberField('بال هر طرف (cm)', item.fields['flangeWidthCm']!),
          ],
          if (item.productId == 'ghameh')
            _dimensionField(
                item, 'threadLengthCm', 'طول رزوه', item.threadLength),
          if (item.productId == 'rebar' && !usesPreset)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                  'طول پیش‌فرض شاخه ۶ متر است؛ در صورت نیاز قابل ویرایش است.',
                  style: TextStyle(fontSize: 11, color: muted)),
            ),
          _numberField(
              widget.workbookOnly
                  ? 'تعداد شاخه / برگ / قطعه'
                  : 'تعداد ${item.spec.pieceLabel} (پیش‌فرض ۱)',
              item.count),
          if (!widget.workbookOnly)
            _numberField('قیمت پایه هر کیلو (تومان؛ اختیاری)', item.pricePerKg,
                helper:
                    'نرخ را خودتان وارد کنید؛ قیمت بازار به‌طور خودکار حدس زده نمی‌شود.'),
          if (evaluation != null) ...[
            Container(
              decoration: BoxDecoration(
                color: const Color(0xfff3f8f8),
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'وزن این ردیف: ${fmt(evaluation.conversion.totalKg, decimals: 3)} کیلوگرم',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, color: teal)),
                    Text(
                        'وزن هر ${item.spec.pieceLabel}: ${fmt(evaluation.conversion.kgPerPiece, decimals: 3)} کیلوگرم',
                        style: const TextStyle(fontSize: 12)),
                    if (!widget.workbookOnly || !item.useExcelCatalog)
                      Text(evaluation.formula,
                          style: const TextStyle(fontSize: 11, color: muted)),
                    if (!widget.workbookOnly &&
                        evaluation.workbookComparison != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(evaluation.workbookComparison!,
                            style: const TextStyle(fontSize: 11, color: muted)),
                      ),
                    if (evaluation.cost != null)
                      Text(
                          'قیمت پایه این قلم: ${fmt(evaluation.cost!.baseCost)} تومان',
                          style: const TextStyle(fontSize: 12)),
                  ]),
            ),
          ] else if (error != null)
            infoBox('ورودی نامعتبر', error, color: Colors.red),
          if (widget.workbookOnly)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              title: const Text('قیمت و خدمات',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              children: [
                _numberField(
                    'قیمت پایه هر کیلو (تومان؛ اختیاری)', item.pricePerKg),
                _serviceControls(item),
              ],
            )
          else ...[
            const Divider(height: 28),
            const Row(children: [
              Expanded(
                  child: Text('عملیات و خدمات همین قلم',
                      style: TextStyle(fontWeight: FontWeight.bold))),
              Icon(Icons.build_outlined, size: 18, color: muted),
            ]),
            const SizedBox(height: 7),
            _serviceControls(item),
          ],
        ]),
      ),
    );
  }

  Widget _serviceControls(_QuickItemDraft item) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(spacing: 5, runSpacing: 0, children: [
            ActionChip(
                visualDensity: VisualDensity.compact,
                label: const Text('+ برش'),
                onPressed: () => _addService(item, 'برش', 'piece')),
            ActionChip(
                visualDensity: VisualDensity.compact,
                label: const Text('+ رزوه و خم'),
                onPressed: () => _addService(item, 'رزوه و خم', 'piece')),
            ActionChip(
                visualDensity: VisualDensity.compact,
                label: const Text('+ پانچ'),
                onPressed: () => _addService(item, 'پانچ', 'manual')),
            ActionChip(
                visualDensity: VisualDensity.compact,
                label: const Text('+ لیزر'),
                onPressed: () => _addService(
                    item, 'لیزر', item.spec.hasMetres ? 'm' : 'piece')),
            ActionChip(
                visualDensity: VisualDensity.compact,
                label: const Text('+ دریل'),
                onPressed: () => _addService(item, 'دریل', 'manual')),
            ActionChip(
                visualDensity: VisualDensity.compact,
                label: const Text('+ خدمت دلخواه'),
                onPressed: () => _addService(item, 'سایر خدمات', 'manual')),
          ]),
          for (final service in item.services) _serviceCard(item, service),
        ],
      );

  Widget _serviceCard(_QuickItemDraft item, _QuickServiceDraft service) {
    final unitLabels = <String, String>{
      'kg': 'کیلوگرم',
      'ton': 'تن',
      if (item.spec.hasMetres) 'm': 'متر',
      if (item.spec.hasArea) 'm2': 'مترمربع',
      'piece': item.spec.pieceLabel,
      'manual': 'تعداد عملیات (دستی)',
      'flat': 'مبلغ ثابت کل',
    };
    return Card(
      color: const Color(0xfff7f9fa),
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Row(children: [
            Expanded(
                child: TextField(
              controller: service.name,
              decoration: const InputDecoration(labelText: 'نام عملیات'),
              onChanged: (_) => setState(() {}),
            )),
            IconButton(
              tooltip: 'حذف عملیات',
              onPressed: () => setState(() {
                item.services.remove(service);
                service.dispose();
              }),
              icon: const Icon(Icons.close),
            ),
          ]),
          _select<String>(
            label: 'مبنای نرخ خدمت',
            value: service.unit,
            options: unitLabels,
            onChanged: (v) => setState(() => service.unit = v),
          ),
          if (service.unit == 'manual')
            _numberField('تعداد عملیات (مثلاً تعداد سوراخ)', service.quantity),
          _numberField(
              'نرخ هر ${unitLabels[service.unit]} (تومان)', service.rate,
              helper: 'تعرفه واردشده توسط شما؛ نرخ پیش‌فرض قرارداده نشده است.'),
        ]),
      ),
    );
  }

  Widget _summaryTable(List<_QuickItemEvaluation?> evaluations) {
    final valid = evaluations.whereType<_QuickItemEvaluation>().toList();
    final totalKg =
        valid.fold<double>(0, (sum, e) => sum + e.conversion.totalKg);
    final base =
        valid.fold<double>(0, (sum, e) => sum + (e.cost?.baseCost ?? 0));
    final services =
        valid.fold<double>(0, (sum, e) => sum + (e.cost?.servicesTotal ?? 0));
    final ship = _read(_shipping, 'کرایه حمل', emptyValue: 0);
    final taxPercent = _read(_tax, 'مالیات', emptyValue: 0);
    if (ship < 0 || taxPercent < 0) {
      throw const FormatException('کرایه و مالیات نمی‌توانند منفی باشند.');
    }
    final taxable = _taxOnServices ? base + services : base;
    final tax = taxable * taxPercent / 100;
    final totalCost = base + services + ship + tax;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('جدول مقادیر و جمع سفارش',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              'اقلام فقط با ورودی‌های معتبر در جمع محاسبه می‌شوند؛ خدمات به قلم مربوط متصل‌اند.',
              style: TextStyle(fontSize: 11, color: muted)),
          const SizedBox(height: 8),
          for (var i = 0; i < _items.length; i++)
            if (i < evaluations.length && evaluations[i] != null)
              _summaryRow(i, _items[i], evaluations[i]!),
          const Divider(height: 24),
          _totalLine(
              widget.workbookOnly ? 'جمع وزن بر اساس کاربرگ' : 'جمع وزن نظری',
              '${fmt(totalKg, decimals: 3)} کیلوگرم',
              strong: true),
          _totalLine('جمع کالا', '${fmt(base)} تومان'),
          _totalLine('جمع خدمات', '${fmt(services)} تومان'),
          _numberField('کرایه حمل کل (تومان)', _shipping),
          _numberField('مالیات (٪)', _tax),
          if (taxPercent > 0)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('مالیات روی جمع کالا و خدمات اعمال شود'),
              value: _taxOnServices,
              onChanged: (v) => setState(() => _taxOnServices = v),
            ),
          _totalLine('مالیات', '${fmt(tax)} تومان'),
          const Divider(),
          _totalLine('جمع نهایی', '${fmt(totalCost)} تومان', strong: true),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                final text = _makeSummary(
                    evaluations, totalKg, base, services, ship, tax, totalCost);
                await Clipboard.setData(ClipboardData(text: text));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('جدول مقادیر کپی شد.')));
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('کپی ریز محاسبات'),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _summaryRow(int index, _QuickItemDraft item, _QuickItemEvaluation e) {
    final selectedId = item.useExcelCatalog
        ? (widget.workbookOnly && item.excelPreset != null
            ? _excelOptionLabel(item, item.excelPreset!)
            : item.excelPreset?.id)
        : item.useTable
            ? item.preset?.id
            : null;
    final servicesCost = e.cost?.servicesTotal ?? 0;
    final rowCost = (e.cost?.baseCost ?? 0) + servicesCost;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: const Color(0xfff6f8f9),
          borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            '${fmt(index + 1)}. ${_products[item.productId]}${selectedId == null ? '' : ' — $selectedId'}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(
            widget.workbookOnly
                ? 'وزن هر شاخه / برگ: ${fmt(e.conversion.kgPerPiece, decimals: 3)} کیلوگرم × ${fmt(e.conversion.totalPieces, decimals: 0)} = ${fmt(e.conversion.totalKg, decimals: 3)} کیلوگرم'
                : 'تعداد ${fmt(e.conversion.totalPieces, decimals: 0)} ${item.spec.pieceLabel} × ${fmt(e.conversion.kgPerPiece, decimals: 3)} kg = ${fmt(e.conversion.totalKg, decimals: 3)} kg',
            style: const TextStyle(fontSize: 12)),
        if (e.cost != null)
          Text(
              'کالا ${fmt(e.cost!.baseCost)} + عملیات ${fmt(servicesCost)} = ${fmt(rowCost)} تومان',
              style: const TextStyle(fontSize: 12)),
        for (final service
            in e.cost?.serviceLines ?? const <OrderServiceLine>[])
          Text(
              '• ${service.name}: ${fmt(service.effectiveQuantity, decimals: 2)} × ${fmt(service.unitPrice)} = ${fmt(service.lineTotal)} تومان',
              style: const TextStyle(fontSize: 11, color: muted)),
      ]),
    );
  }

  Widget _totalLine(String label, String value, {bool strong = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontWeight:
                          strong ? FontWeight.bold : FontWeight.normal))),
          Text(value,
              style: TextStyle(
                  fontWeight: strong ? FontWeight.bold : FontWeight.normal,
                  color: strong ? teal : null)),
        ]),
      );

  String _makeSummary(List<_QuickItemEvaluation?> evaluations, double kg,
      double base, double service, double ship, double tax, double total) {
    final out = StringBuffer('حساب سریع آیرون‌پین\n');
    for (var i = 0; i < _items.length; i++) {
      final e = i < evaluations.length ? evaluations[i] : null;
      if (e == null) continue;
      out.writeln(
          '${i + 1}. ${_products[_items[i].productId]}: ${fmt(e.conversion.totalKg, decimals: 3)} kg');
      for (final service
          in e.cost?.serviceLines ?? const <OrderServiceLine>[]) {
        out.writeln(
            '   ${service.name}: ${fmt(service.effectiveQuantity, decimals: 2)} × ${fmt(service.unitPrice)} = ${fmt(service.lineTotal)} تومان');
      }
    }
    out
      ..writeln('جمع وزن نظری: ${fmt(kg, decimals: 3)} kg')
      ..writeln('جمع کالا: ${fmt(base)} تومان')
      ..writeln('جمع خدمات: ${fmt(service)} تومان')
      ..writeln('حمل: ${fmt(ship)} تومان')
      ..writeln('مالیات: ${fmt(tax)} تومان')
      ..writeln('جمع نهایی: ${fmt(total)} تومان');
    return out.toString();
  }

  @override
  Widget build(BuildContext context) {
    final evaluations = <_QuickItemEvaluation?>[];
    for (final item in _items) {
      try {
        evaluations.add(_evaluate(item));
      } catch (_) {
        evaluations.add(null);
      }
    }
    Widget summary;
    try {
      summary = _summaryTable(evaluations);
    } on FormatException catch (e) {
      summary =
          infoBox('ورودی جمع سفارش نامعتبر', e.message, color: Colors.red);
    }

    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(widget.workbookOnly ? 'ماشین حساب' : 'حساب سریع',
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(
        widget.workbookOnly
            ? 'کالا را انتخاب کنید؛ مقادیر و وزن هر شاخه یا برگ از کاربرگ اکسل نمایش داده می‌شود.'
            : 'وزن نظری چند قلم فولادی، عملیات هر قلم و جمع سفارش؛ نرخ خدمات را دستی وارد کنید.',
        style: const TextStyle(fontSize: 12, color: muted),
      ),
      if (!widget.workbookOnly)
        infoBox('مبنای محاسبه',
            'ابعاد و وزن‌های مرجع با منبع/فرض در هر قلم مشخص‌اند. نتیجه برآورد نظری است و وزن باسکول یا فاکتور کارخانه برای تسویه اولویت دارد.'),
      for (var i = 0; i < _items.length; i++) _itemCard(_items[i], i),
      OutlinedButton.icon(
        onPressed: () => setState(() {
          final item = _QuickItemDraft('rebar');
          if (widget.workbookOnly) {
            item.useExcelCatalog = true;
            _applyExcelPreset(item, item.excelPreset);
          }
          _items.add(item);
        }),
        icon: const Icon(Icons.add),
        label: const Text('افزودن قلم'),
      ),
      const SizedBox(height: 12),
      summary,
      const SizedBox(height: 30),
    ]);
  }
}
