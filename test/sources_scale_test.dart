import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ironpin/data/controller.dart';
import 'package:ironpin/data/store.dart';
import 'package:ironpin/domain/market.dart';
import 'package:ironpin/ui/sources_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _CountedQuotes extends ListBase<Quote> {
  _CountedQuotes(this.data);
  final List<Quote> data;
  int reads = 0;
  @override
  int get length => data.length;
  @override
  set length(int value) => throw UnsupportedError('fixed fixture');
  @override
  Quote operator [](int index) {
    reads++;
    return data[index];
  }

  @override
  void operator []=(int index, Quote value) =>
      throw UnsupportedError('fixed fixture');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MarketController controller;
  setUpAll(() async {
    sqfliteFfiInit();
    controller = MarketController(await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi));
  });
  tearDownAll(() async {
    controller.dispose();
    await controller.store.close();
  });

  testWidgets(
      'Sources entry stays lazy and indexes 60,000 active rows in slices',
      (tester) async {
    final date = DateTime.utc(2026, 12, 12);
    final quotes = _CountedQuotes(List.generate(
      60000,
      (i) => Quote(
        id: '$i',
        endpoint: 'bulk-${i % 20}',
        seller: 'فولاد آزمایشی',
        title: 'ورق سیاه ST37 کد $i',
        category: 'ورق',
        unit: 'کیلوگرم',
        fetchedAt: date,
        sourceUrl: '',
        amount: 44000 + i % 100,
        details: const {'کارخانه': 'مبارکه', 'ضخامت': '۳', 'عرض': '۱٫۵ متر'},
      ),
      growable: false,
    ));
    controller.quotes = quotes;
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SourcesPage(c: controller))));
    // This is the critical regression guard: a frame to enter Sources must
    // never iterate the active quote collection on the UI thread.
    expect(quotes.reads, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpAndSettle(const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate, const Duration(minutes: 2));
    expect(quotes.reads, 0,
        reason: 'no product selected means no archive scan');
    expect(
        find.text('برای دیدن منابع، یک کالا را انتخاب کنید.'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'ورق'));
    // Slices yield between frames; the interaction has returned before the scan.
    await tester.pump();
    expect(quotes.reads, lessThan(60000));
    await tester.pumpAndSettle(const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate, const Duration(minutes: 2));
    expect(find.textContaining('منبع‌های دارای این کالا'), findsOneWidget);
    expect(find.text('bulk-0'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('source-all-items-toggle')));
    await tester.pumpAndSettle();
    expect(find.textContaining('ردیف‌های منبع (۶۰٬۰۰۰)'), findsOneWidget);
    expect(find.text('نمایش همهٔ آیتم‌های این کالا از همهٔ منابع'),
        findsOneWidget);
    expect(find.text('مالیات: خاموش'), findsOneWidget);
    await tester.tap(find.text('مالیات: خاموش'));
    await tester.pumpAndSettle();
    expect(find.text('مالیات بر ارزش افزوده'), findsOneWidget);
    await tester.tap(find.text('لغو'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
