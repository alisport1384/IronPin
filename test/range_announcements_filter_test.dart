import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ironpin/data/store.dart';
import 'package:ironpin/domain/market.dart';

/// «اعلام‌های نتیجه» shows offers the user can act on. A row without a number
/// is not among them — it is counted and named under «علت نبودن در آمار»
/// instead, so the list never shows an entry whose price column would read
/// «تماس / مبلغ نامعلوم».
Quote priced() => Quote(
    id: 'p7',
    endpoint: 'catalog',
    seller: 'فروشنده۷',
    title: 'محصول۰۰۸',
    brand: 'مبارکه',
    category: 'ورق',
    size: '16',
    thickness: '3',
    dimensions: '1000x2000',
    grade: 'A3',
    amount: 130.0,
    unit: 'kg',
    currency: 'تومان',
    sourceDateRaw: DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 1))
        .toIso8601String(),
    fetchedAt: DateTime.now().toUtc(),
    sourceUrl: 'https://example.com/7');

Quote unpriced() => Quote(
    id: 'p8',
    endpoint: 'catalog',
    seller: 'فروشنده۸',
    title: 'محصول۰۰۸',
    brand: 'مبارکه',
    category: 'ورق',
    size: '16',
    thickness: '3',
    dimensions: '1000x2000',
    grade: 'A3',
    amount: null,
    unit: 'kg',
    currency: 'تومان',
    sourceDateRaw: DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 2))
        .toIso8601String(),
    fetchedAt: DateTime.now().toUtc(),
    sourceUrl: 'https://example.com/8');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('a row without a price is rejected before announcement listing',
      () async {
    final store = await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi);
    try {
      await store.saveSnapshot('catalog', [priced(), unpriced()]);
      expect((await store.latest()).map((q) => q.id), ['p7']);
      final report = await store.rangeReport(DateTime.now().toUtc());
      expect(report.quotes.map((q) => q.id).toSet(), {'p7'});
      expect(report.products.map((p) => p.example.id), ['p7']);
      expect(report.ranges, isNotEmpty);
    } finally {
      await store.close();
    }
  });
}
