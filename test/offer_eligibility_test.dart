import 'package:flutter_test/flutter_test.dart';
import 'package:ironpin/domain/market.dart';
import 'package:ironpin/domain/price_range.dart';

Quote _offer({
  String id = 'offer',
  double? amount = 100,
  String unit = 'kg',
  String title = 'میلگرد 16 A3',
  String category = 'میلگرد',
  String? thickness,
  double? pieceKg,
}) =>
    Quote(
      id: id,
      endpoint: 'source',
      seller: 'seller',
      title: title,
      category: category,
      thickness: thickness,
      unit: unit,
      amount: amount,
      pieceKg: pieceKg,
      sourceUrl: '',
      sourceDateRaw: '2026-12-12T08:00:00Z',
      fetchedAt: DateTime.utc(2026, 12, 12, 9),
    );

void main() {
  test('offers require a positive price and a known unit or explicit measure',
      () {
    expect(_offer().isEligibleOffer, isTrue);
    expect(_offer(unit: 'piece').isEligibleOffer, isTrue);
    expect(_offer(unit: 'unknown', pieceKg: 12).isEligibleOffer, isTrue);
    expect(_offer(amount: null).isEligibleOffer, isFalse);
    expect(_offer(amount: 0).isEligibleOffer, isFalse);
    expect(_offer(amount: null, unit: 'kg').isEligibleOffer, isFalse);
    expect(_offer(unit: 'unknown').isEligibleOffer, isFalse);
    expect(_offer(title: 'ورق سیاه', category: 'ورق').isEligibleOffer, isFalse);
    expect(
        _offer(title: 'ورق سیاه', category: 'ورق', thickness: '3')
            .isEligibleOffer,
        isTrue);
    expect(_offer().hasRequiredOfferSpecs, isTrue,
        reason: 'thickness is optional outside sheet items');
  });

  test('range reports exclude incomplete offers from displayed inputs', () {
    final at = DateTime.utc(2026, 12, 12, 10);
    final valid = _offer();
    final report = calculateRanges([
      valid,
      _offer(id: 'no-unit', unit: 'unknown'),
      _offer(id: 'no-price', amount: null),
    ], at);
    expect(report.quotes.map((q) => q.id), ['offer']);
    expect(report.excluded['بدون قیمت، وزن یا واحد معتبر'], 2);
  });

  test('include-unpriced cannot bypass the complete-offer rule', () {
    final filter = MarketFilter()..includeUnpriced = true;
    expect(filter.matches(_offer(amount: null), DateTime.utc(2026, 12, 12)),
        isFalse);
    expect(filter.matches(_offer(unit: 'unknown'), DateTime.utc(2026, 12, 12)),
        isFalse);
    expect(filter.matches(_offer(unit: 'piece'), DateTime.utc(2026, 12, 12)),
        isTrue);
  });
}
