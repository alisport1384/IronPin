import 'dart:io';
import 'dart:convert';
import 'package:ironpin/ui/info_page.dart';
import 'package:ironpin/ui/prices_page.dart';
import 'package:ironpin/domain/text_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ironpin/main.dart';
import 'package:ironpin/data/controller.dart';
import 'package:ironpin/data/store.dart';
import 'package:ironpin/data/sources.dart';
import 'package:ironpin/ui/calculator_page.dart';
import 'package:ironpin/ui/quick_calculator_view.dart';
import 'package:ironpin/domain/market.dart';
import 'package:ironpin/ui/chart_page.dart';
import 'package:ironpin/ui/backup_panel.dart';

void main() {
  late MarketController c;
  setUpAll(() async {
    sqfliteFfiInit();
    final loader = FontLoader('Vazirmatn')
      ..addFont(rootBundle.load('assets/Vazirmatn-Regular.ttf'));
    await loader.load();
  });
  setUp(() async {
    final store = await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi);
    c = MarketController(store);
    c.cities = ['مشهد', 'تهران', 'اصفهان', 'تبریز'];
    c.autoRefresh = false;
    // Historical rendering/lazy tests opt out of the new recent-week default.
    c.filter
      ..recentWeek = false
      ..sort = 'asc';
  });
  tearDown(() async {
    c.dispose();
    await c.store.close();
  });
  testWidgets(
      'full backup panel is visible and explains non-destructive restore',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: ListView(children: [BackupPanel(c: c)]))));
    expect(find.text('بکاپ کامل روی هارد و بازیابی بدون حذف'), findsOneWidget);
    expect(find.text('ذخیره بکاپ کامل روی هارد / USB'), findsOneWidget);
    expect(find.text('انتخاب فایل و بازیابی ادغامی'), findsOneWidget);
    expect(
        find.textContaining('قیمت‌ها و تاریخچهٔ فعلی پاک یا جایگزین نمی‌شوند'),
        findsOneWidget);
  });

  testWidgets('RTL app has eight working tabs and truthful empty state',
      (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(IronPinApp(controller: c));
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await t.pumpAndSettle();
    expect(find.text('منابع'), findsOneWidget);
    expect(find.text('قیمت‌ها'), findsOneWidget);
    expect(find.text('نمودار'), findsOneWidget);
    expect(find.text('رنج‌گیری'), findsOneWidget);
    expect(find.text('ماشین حساب'), findsOneWidget);
    expect(find.text('حساب دستی'), findsOneWidget);
    expect(find.text('حساب سریع'), findsOneWidget);
    expect(find.text('اطلاعات'), findsOneWidget);
    expect(find.text('هنوز قیمتی دریافت نشده'), findsOneWidget);
    await t.tap(find.text('منابع'));
    await t.pumpAndSettle();
    expect(find.text('جست‌وجوی منابع'), findsOneWidget);
    expect(
        find.text(
            'برای این کالا هنوز ردیف دریافت‌شده‌ای در آرشیو دستگاه نیست.'),
        findsOneWidget);
    await t.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text('قیمت‌ها')));
    await t.pumpAndSettle();
    final element = t.element(find.byType(NavigationBar));
    expect(Directionality.of(element), TextDirection.rtl);
    await t.tap(find.text('نمودار'));
    await t.pumpAndSettle();
    expect(find.text('سری قابل نمایش وجود ندارد'), findsOneWidget);
    await t.tap(find.text('ماشین حساب'));
    await t.pumpAndSettle();
    expect(find.byType(QuickCalculatorView), findsOneWidget);
    expect(find.text('ورق'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.text('انتخاب از داده‌های کاربرگ اکسل'), findsNothing);
    await t.tap(find.text('حساب سریع').last);
    await t.pumpAndSettle();
    expect(find.byType(QuickCalculatorView, skipOffstage: false),
        findsNWidgets(2));
    final quickWeight = find.textContaining('وزن این ردیف: ۳۱٫۴۰۰ کیلوگرم');
    await t.scrollUntilVisible(quickWeight, 400,
        scrollable: find.byType(Scrollable).first);
    expect(quickWeight, findsOneWidget);
    final quickSummary = find.text('جدول مقادیر و جمع سفارش');
    await t.scrollUntilVisible(quickSummary, 400,
        scrollable: find.byType(Scrollable).first);
    expect(quickSummary, findsOneWidget);
    await t.tap(find.text('اطلاعات'));
    await t.pumpAndSettle();
    expect(find.text('اطلاعات و منابع'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'manual workbook calculator edits values and changes computed weight',
      (t) async {
    await t.pumpWidget(IronPinApp(controller: c));
    await t.pumpAndSettle();
    await t.tap(find.text('حساب دستی'));
    await t.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('workbook-manual-changes')), findsOneWidget);

    String rowWeight() =>
        t.widget<Text>(find.textContaining('وزن این ردیف:').first).data!;
    final before = rowWeight();
    final manualSwitch = find.byKey(const ValueKey('workbook-manual-changes'));
    await t.ensureVisible(manualSwitch);
    t.widget<SwitchListTile>(manualSwitch).onChanged!(true);
    await t.pumpAndSettle();
    final thickness = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        (widget.decoration?.labelText ?? '').contains('ضخامت'));
    expect(thickness, findsOneWidget);
    await t.ensureVisible(thickness);
    await t.enterText(thickness, '۱۰');
    await t.pumpAndSettle();
    expect(rowWeight(), isNot(before));

    expect(t.takeException(), isNull);
  });

  testWidgets(
      'sources tab filters by calculator product and actual source rows',
      (t) async {
    c.quotes = SourceParser.parse(
        endpoints.first,
        File('test/fixtures/melal_rebar.html').readAsStringSync(),
        DateTime.utc(2026, 12, 10));
    c.filter.windowDays = 0;
    await t.pumpWidget(IronPinApp(controller: c));
    await t.pumpAndSettle();
    await t.tap(find.text('منابع'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, 'میلگرد'));
    await t.pumpAndSettle();
    expect(find.text('آهن ملل • میلگرد'), findsOneWidget);
    expect(find.text('آهن ملل • ورق'), findsNothing);
    await t.tap(find.text('آهن ملل • میلگرد'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('source-spec-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('source-field-city')), findsOneWidget);
    expect(find.textContaining('ردیف‌های منبع'), findsOneWidget);
    final sourceDate = find.textContaining('تاریخ منبع');
    for (var i = 0; i < 8 && sourceDate.evaluate().isEmpty; i++) {
      await t.drag(find.byKey(const PageStorageKey('source-browser')),
          const Offset(0, -450));
      await t.pumpAndSettle();
    }
    expect(sourceDate, findsWidgets);
    expect(sourceDate, findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'Sources city filter applies to all-source product view, not loading city',
      (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    c.quotes = [
      Quote(
        id: 'seller-mashhad',
        endpoint: 'seller-mashhad',
        seller: 'فروشنده مشهد',
        sellerCity: 'مشهد',
        loading: 'شیراز',
        loadingCity: 'شیراز',
        title: 'میلگرد مشهد',
        category: 'میلگرد',
        unit: 'kg',
        amount: 50000,
        fetchedAt: DateTime.utc(2026, 12, 12),
        sourceUrl: '',
        details: const {'شهر بارگیری': 'شیراز'},
      ),
      Quote(
        id: 'seller-tehran',
        endpoint: 'seller-tehran',
        seller: 'فروشنده تهران',
        sellerCity: 'تهران',
        title: 'میلگرد تهران',
        category: 'میلگرد',
        unit: 'kg',
        amount: 51000,
        fetchedAt: DateTime.utc(2026, 12, 12),
        sourceUrl: '',
      ),
    ];
    c.filter.windowDays = 0;
    await t.pumpWidget(IronPinApp(controller: c));
    await t.pumpAndSettle();
    await t.tap(find.text('منابع'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, 'میلگرد'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('source-all-items-toggle')));
    await t.pumpAndSettle();

    final cityFilter = find.byKey(const ValueKey('source-field-city'));
    await t.scrollUntilVisible(cityFilter, 200,
        scrollable: find.byType(Scrollable).first, maxScrolls: 10);
    await t.tap(cityFilter);
    await t.pumpAndSettle();
    await t.tap(find.text('مشهد').last);
    await t.pumpAndSettle();

    expect(find.text('میلگرد مشهد'), findsOneWidget);
    expect(find.text('میلگرد تهران'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'observed real fixture offers render without overflow on narrow screen',
      (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    c.quotes = SourceParser.parse(
        endpoints.first,
        File('test/fixtures/melal_rebar.html').readAsStringSync(),
        DateTime.utc(2026, 11, 5));
    // The fixture rows are dated; this test is about rendering them.
    c.filter.windowDays = 0;
    await t.pumpWidget(IronPinApp(controller: c));
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await t.pumpAndSettle();
    expect(find.text('میلگرد ۱۲ ذوب آهن اصفهان'), findsWidgets);
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('فیلتر قیمت و مشخصات'));
    await t.pumpAndSettle();
    expect(find.text('فیلتر بازار'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('calculator accepts defaults and computes a real result',
      (t) async {
    await t
        .pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorPage())));
    await t.pumpAndSettle();
    await t.tap(find.text('فرمولی کلاسیک'));
    await t.pumpAndSettle();
    final button = find.text('محاسبه');
    await t.scrollUntilVisible(button, 500,
        scrollable: find.byType(Scrollable).first);
    await t.tap(button);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('وزن کل برآوردی'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('وزن کل برآوردی'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'thousands of offers use a lazy chart search, not an eager dropdown',
      (t) async {
    c.quotes = List.generate(
        6000,
        (i) => Quote(
            id: 'offer-$i',
            endpoint: 'e',
            seller: 'فروشنده آزمایشی',
            title: 'ورق ${i.isEven ? 8 : 10} میل',
            category: 'ورق',
            brand: 'brand',
            unit: 'kg',
            amount: 1000 + i.toDouble(),
            sourceUrl: 'https://example.com',
            fetchedAt: DateTime.now()));
    await t.runAsync(() async {
      c.filtered;
      while (c.filtering) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await t.pumpWidget(IronPinApp(controller: c));
    await t.pumpAndSettle();
    await t.tap(find.text('نمودار'));
    await t.pump();
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.byType(QuoteSearch), findsNothing);
    expect(
        find.byType(DropdownMenuItem<String>).evaluate().length, lessThan(10));
    await t.tap(find.byWidgetPredicate((w) => w is OutlinedButton).first);
    await t.pumpAndSettle();
    expect(find.byType(ListTile).evaluate().length, lessThan(30));
    await t.enterText(find.byType(TextField), '10');
    await t.pumpAndSettle();
    expect(find.textContaining('ورق ۱۰ میل'), findsWidgets);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'calculator tab uses workbook-only view; quick tab stays complete',
      (t) async {
    await t.pumpWidget(IronPinApp(controller: c));
    await t.pumpAndSettle();
    await t.tap(find.text('ماشین حساب'));
    await t.pumpAndSettle();
    expect(find.byType(QuickCalculatorView), findsOneWidget);
    expect(find.text('ورق'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);

    await t.tap(find.text('حساب سریع').last);
    await t.pumpAndSettle();
    expect(find.byType(QuickCalculatorView, skipOffstage: false),
        findsNWidgets(2));
    expect(find.text('نوع کالا'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'beginner sheet example gives 31.4 kg without millimetre confusion',
      (t) async {
    await t
        .pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorPage())));
    await t.pumpAndSettle();
    await t.tap(find.text('فرمولی کلاسیک'));
    await t.pumpAndSettle();
    await t.tap(find.text('میلگرد'));
    await t.pumpAndSettle();
    await t.tap(find.text('ورق').last);
    await t.pumpAndSettle();
    final calculate = find.text('محاسبه');
    await t.scrollUntilVisible(calculate, 400,
        scrollable: find.byType(Scrollable).first);
    await t.tap(calculate);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('۳۱٫۴۰۰ کیلوگرم'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('۳۱٫۴۰۰ کیلوگرم'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'beginner beam uses declared branch mass, never a guessed size table',
      (t) async {
    await t
        .pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorPage())));
    await t.pumpAndSettle();
    await t.tap(find.text('فرمولی کلاسیک'));
    await t.pumpAndSettle();
    await t.tap(find.text('میلگرد'));
    await t.pumpAndSettle();
    await t.tap(find.text('تیرآهن، نبشی یا ناودانی — با وزن فروشنده').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '155');
    final calculate = find.text('محاسبه');
    await t.scrollUntilVisible(calculate, 400,
        scrollable: find.byType(Scrollable).first);
    await t.tap(calculate);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('۱۵۵٫۰۰۰ کیلوگرم'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('۱۵۵٫۰۰۰ کیلوگرم'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'domestic directory filters owner, city and platform without fake rates',
      (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    c.registry = jsonDecode(File('assets/registry.json').readAsStringSync());
    await t.pumpWidget(MaterialApp(home: Scaffold(body: InfoPage(c: c))));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byType(TextField), 500,
        scrollable: find.byType(Scrollable).first, maxScrolls: 40);
    await t.enterText(find.byType(TextField), 'رادمان');
    await t.pumpAndSettle();
    await t.tap(find.text('شهر سراسری: تمام شهرها'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'مشهد');
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ListTile, 'مشهد'));
    await t.pumpAndSettle();
    // آدرس‌ها پشت منوی کشویی تب اطلاعات پنهان شده است.
    await t.scrollUntilVisible(find.text('باز کردن'), 100,
        scrollable: find.byType(Scrollable).first, maxScrolls: 30);
    await t.tap(find.text('باز کردن'));
    await t.pumpAndSettle();
    await t.tap(find.text('آدرس‌ها'));
    await t.pumpAndSettle();
    final sheetScroll = find.descendant(
        of: find.byKey(const Key('info-section-sheet')),
        matching: find.byType(Scrollable));
    await t.scrollUntilVisible(find.text('همه پیام‌رسان‌ها'), 150,
        scrollable: sheetScroll, maxScrolls: 30);
    // scrollUntilVisible may stop as soon as a lazily-built row enters the
    // tree; move it fully into the viewport before tapping.
    await t.drag(sheetScroll, const Offset(0, -200));
    await t.pumpAndSettle();
    await t.tap(find.text('همه پیام‌رسان‌ها'));
    await t.pumpAndSettle();
    await t.tap(find.text('ایتا').last);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('رادمان آهن • ایتا'), 150,
        scrollable: sheetScroll);
    expect(find.text('رادمان آهن • ایتا'), findsOneWidget);
    expect(find.text('رادمان آهن • روبیکا'), findsNothing);
    expect(find.text('نوین پارس • بله'), findsNothing);
    expect(t.takeException(), isNull);
  });
  test(
      'controller starts on the one-month window, latest-first, while discovered sources stay opt-in',
      () async {
    final other = MarketController(c.store);
    // The primary window is one month and it is the tab's default filter; the
    // «only this week» switch is a separate, off-by-default narrowing.
    expect(other.discoveryDays, 30);
    expect(other.filter.windowDays, 30);
    expect(other.filter.recentWeek, false);
    expect(other.pricesDays, -1, reason: 'the tab inherits the parent window');
    expect(other.pricesWindow, other.discoveryDays);
    expect(other.filter.sort, 'latest');
    final total = other.availableEndpoints.length;
    await other.addPublicSource('https://rubika.ir/TahamtanIron');
    expect(other.availableEndpoints.length, total);
    expect(other.enabled, contains('public-rubika-tahamtaniron'));
    await other.addPublicSource('https://eitaa.com/user_added_steel');
    expect(other.availableEndpoints.length, total + 1);
    expect(await other.store.setting('discoveredSources'),
        contains('user_added_steel'));
    other.dispose();
  });
  testWidgets('unknown pricing basis is not relabelled as a kilogram price',
      (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final q = TextPriceEngine.analyze(
            text: '1405/8/15\nمیلگرد 16 : 125000 تومان',
            endpoint: 'test',
            seller: 'آهن',
            sourceUrl: 'https://eitaa.com/steel',
            fetchedAt: DateTime.now(),
            postId: '1')
        .single;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: QuoteCard(q: q, basis: 'kg', onChart: () {})))));
    await t.pumpAndSettle();
    expect(find.text('تومان • واحد: نامشخص'), findsOneWidget);
    expect(find.text('تومان / کیلوگرم'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'compact feed hides manual analyzer; tap expands specifications then arrow opens full evidence',
      (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    c.quotes = List.generate(
        16,
        (i) => Quote(
            id: 'dense-$i',
            endpoint: 'e',
            seller: 'فروشنده آزمایشی',
            sellerCity: 'مشهد',
            title: 'ورق سیاه ${i + 1} میل',
            category: 'ورق',
            unit: 'kg',
            amount: 125000 + i.toDouble(),
            sourceUrl: 'https://example.com',
            fetchedAt: DateTime.now(),
            details: {'شاهد ردیف': 'شاهد مستقل ردیف'}));
    await t.pumpWidget(IronPinApp(controller: c));
    await t.pumpAndSettle();
    expect(find.text('تحلیل متن کانال'), findsNothing);
    expect(find.text('فروشنده آزمایشی • دفتر مشهد'), findsNothing);
    final rows = find.byType(QuoteCard).evaluate().where((e) {
      final r = e.renderObject;
      if (r is! RenderBox || !r.hasSize) return false;
      final y = r.localToGlobal(Offset.zero).dy;
      return y > 0 && y + r.size.height < 760;
    }).length;
    expect(rows, greaterThanOrEqualTo(6));
    await t.tap(find.text('ورق سیاه ۱ میل'));
    await t.pumpAndSettle();
    expect(find.text('فروشنده آزمایشی • دفتر مشهد'), findsOneWidget);
    expect(find.text('شاهد مستقل ردیف'), findsNothing);
    await t.scrollUntilVisible(find.text('جزئیات بیشتر'), 100,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('جزئیات بیشتر'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('شاهد مستقل ردیف'), 200,
        scrollable: find
            .descendant(
                of: find.byType(DraggableScrollableSheet),
                matching: find.byType(Scrollable))
            .first);
    expect(find.text('شاهد مستقل ردیف'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'source rows are compact and reveal health/toggle only after opening',
      (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: InfoPage(c: c))));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('باز کردن'), 100,
        scrollable: find.byType(Scrollable).first, maxScrolls: 30);
    await t.tap(find.text('باز کردن'));
    await t.pumpAndSettle();
    await t.tap(find.text('منابع داخلی'));
    await t.pumpAndSettle();
    final sheetScroll = find.descendant(
        of: find.byKey(const Key('info-section-sheet')),
        matching: find.byType(Scrollable));
    await t.scrollUntilVisible(find.text(endpoints.first.name), 200,
        scrollable: sheetScroll);
    expect(find.text('هنوز آزموده نشده'), findsNothing);
    await t.tap(find.text(endpoints.first.name));
    await t.pumpAndSettle();
    expect(find.text('هنوز آزموده نشده'), findsOneWidget);
    expect(find.text('دریافت از این منبع'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('typed sheet 3 query uses semantic engine in the price feed',
      (t) async {
    c.quotes = [
      for (final n in [3, 30, 13])
        Quote(
            id: 'sheet-$n',
            endpoint: 'e',
            seller: 'فروشنده',
            title: 'ورق سیاه $n میل',
            category: 'ورق',
            unit: 'kg',
            amount: 130003,
            sourceUrl: 'https://example.com',
            fetchedAt: DateTime.now())
    ];
    await t.pumpWidget(IronPinApp(controller: c));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'ورق ۳');
    await t.pumpAndSettle();
    expect(c.filtered.length, 1);
    expect(find.text('ورق سیاه ۳ میل'), findsOneWidget);
    expect(find.text('ورق سیاه 30 میل'), findsNothing);
    expect(find.text('ورق • ضخامت 3 میلی‌متر'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
