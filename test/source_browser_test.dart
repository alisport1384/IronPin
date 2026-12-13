import 'package:flutter_test/flutter_test.dart';
import 'package:ironpin/domain/market.dart';
import 'package:ironpin/domain/source_browser.dart';

Quote _quote(String id,
        {String title = 'ورق سیاه ST37',
        double? amount = 120000,
        String endpoint = 'shop',
        String? thickness = '3',
        String raw = '',
        Map<String, String> extra = const {}}) =>
    Quote(
      id: id,
      endpoint: endpoint,
      seller: 'فروشنده تست',
      title: title,
      category: 'ورق',
      thickness: thickness,
      unit: 'کیلوگرم',
      fetchedAt: DateTime.utc(2026, 12, 12),
      sourceUrl: '',
      amount: amount,
      details: {...extra, if (raw.isNotEmpty) 'مبلغ استخراج‌شده': raw},
    );

void main() {
  test('source recognition includes priced matching rows only', () async {
    final input = [
      _quote('priced'),
      _quote('other', endpoint: 'second', amount: 45000),
      _quote('unpriced', amount: null),
      _quote('zero', amount: 0),
      _quote('text-price', amount: null, raw: '۱۲۰٬۰۰۰ تومان'),
      _quote('wrong-product', title: 'میلگرد آجدار', amount: 60000),
    ];
    final groups = await indexSources(input, 'plate', () => false);
    expect(groups, isNotNull);
    expect(groups!.keys.toList(), ['shop', 'second']);
    expect(groups.values.expand((rows) => rows).map((q) => q.id),
        ['priced', 'text-price', 'other']);
    expect(groups.values.expand((rows) => rows).any((q) => q.amount == 0),
        isFalse);
  });

  test('city filter matches the source city instead of doing nothing',
      () async {
    final rows = [
      _quote('tehran', extra: const {'شهر': 'تهران'}),
      _quote('tabriz', extra: const {'استان': 'تبریز'}),
      _quote('loading-city', extra: const {}),
    ];
    expect(SourceField.city.read(rows[0]), 'تهران');
    expect(SourceField.city.read(rows[1]), 'تبریز');
    final visible = await filterSourceRows(
        rows, {SourceField.city: 'تهران'}, '', () => false);
    expect(visible!.map((q) => q.id), ['tehran']);
  });

  test('seller city filter does not confuse a dispatch city with source city',
      () async {
    final row = Quote(
      id: 'seller-mashhad-loading-shiraz',
      endpoint: 'shop',
      seller: 'فروشنده مشهد',
      sellerCity: 'مشهد',
      loading: 'شیراز',
      loadingCity: 'شیراز',
      title: 'ناودانی 14',
      category: 'ناودانی',
      unit: 'kg',
      fetchedAt: DateTime.utc(2026, 12, 12),
      sourceUrl: '',
      amount: 50000,
      details: const {'شهر بارگیری': 'شیراز', 'شهر': 'تهران'},
    );

    expect(SourceField.city.read(row), 'مشهد');
    expect(SourceField.location.read(row), 'شیراز');
    final sellerCityRows = await filterSourceRows(
        [row], {SourceField.city: 'مشهد'}, '', () => false);
    final loadingCityRows = await filterSourceRows(
        [row], {SourceField.city: 'شیراز'}, '', () => false);
    expect(sellerCityRows!.map((q) => q.id), [row.id]);
    expect(loadingCityRows, isEmpty);
  });

  test('all-source view keeps sources grouped in first-seen source order',
      () async {
    final input = [
      _quote('a1', endpoint: 'a'),
      _quote('b1', endpoint: 'b'),
      _quote('a2', endpoint: 'a'),
    ];
    final groups = await indexSources(input, 'plate', () => false);
    expect(groups!.values.expand((rows) => rows).map((q) => q.id),
        ['a1', 'a2', 'b1']);
  });
}
