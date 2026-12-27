import 'package:flutter_test/flutter_test.dart';
import 'package:ironpin/data/source_finder_io.dart';
import 'package:ironpin/domain/abroad_places.dart';
import 'package:ironpin/domain/maps_link.dart';
import 'package:ironpin/domain/searcher.dart';
import 'package:ironpin/domain/source_finder.dart';

/// The P1 port: the place rules the external scanner (qwenscanner `place.js`)
/// keeps for every discovered source, now in the app's own engine — the
/// abroad gazetteer, the presence rung, the source-name rungs and the border
/// decision for pins that fall inside Iran's bounding box but outside Iran.
void main() {
  group('a pin on the border', () {
    test('دبی is not in Iran, even inside the bounding box', () {
      final info = parseMapsUrl(
          'https://www.google.com/maps/place/x/@25.2048,55.2708,15z');
      expect(info.inIran, false);
      expect(info.city, 'دبی');
      expect(info.country, 'امارات');
      expect(info.hasCoordinates, true);
      expect(info.evidence, contains('بیرون از ایران (امارات)'));
    });

    test('اصفهان stays Iranian and names its province', () {
      final info = parseMapsUrl(
          'https://www.google.com/maps/place/اصفهان/@32.6546,51.668,14z');
      expect(info.inIran, true);
      expect(info.country, isEmpty);
      expect(info.city, isNotEmpty);
      expect(info.evidence, isNot(contains('بیرون از ایران')));
    });

    test('a pin in the open sea stays refused, not guessed', () {
      final info = parseMapsUrl('https://www.google.com/maps/@12.0,65.0,12z');
      expect(info.inIran, false);
      expect(info.city, isEmpty);
      expect(info.hasCoordinates, false);
    });
  });

  group('abroad names in text', () {
    test('«گزارش دوشنبه» is the weekday, not تاجیکستان', () {
      expect(abroadOfSeller('گزارش دوشنبه بازار').city, isEmpty);
      expect(abroadOfSeller('دفاتر ما در دوشنبه، تاجیکستان').city, 'دوشنبه');
    });

    test('«نجف‌آباد» is an Iranian district, not عراق', () {
      expect(abroadHits('نجف آباد').isEmpty, true);
      expect(abroadHits('دفتر نجف آباد').isEmpty, true);
    });

    test('a standard is never a place of business', () {
      expect(abroadOfSeller('کیفیت آمریکا بالا رفته').city, isEmpty);
      expect(abroadOfSeller('کیفیت آمریکا بالا رفته').country, isEmpty);
    });

    test('a country name in free text is a market, not the seller', () {
      // «اروپا» appears but the sentence is not about the seller.
      expect(abroadOfSeller('قیمت میلگرد برای اروپا').country, isEmpty);
    });

    test('a sentence about the seller names the place', () {
      expect(abroadOfSeller('دفتر فروش ما در دبی').city, 'دبی');
      expect(abroadOfSeller('انبار اصلی در اربیل').country, 'عراق');
      // The address line is the strongest abroad evidence.
      expect(
          abroadOfSeller('blah', address: 'آدرس: استانبول، منطقه ۳').city,
          'استانبول');
    });

    test('«اربیل» wins over «عراق» even when the country comes first', () {
      final r = abroadIn('عراق - اربیل، شهرک صنعتی');
      expect(r.city, 'اربیل');
      expect(r.country, 'عراق');
    });
  });

  group('the presence rung', () {
    test('an office sentence names the seller’s city', () {
      expect(presencePlace('انبار ما در بناب موجود است')!.city, 'بناب');
    });

    test('«ارسال به تهران» is a destination, not a presence', () {
      expect(presencePlace('ارسال به تهران بصورت روزانه'), isNull);
    });

    test('a mill designation is never read as the seller’s place', () {
      expect(presencePlace('میلگرد نیشابور موجود است'), isNull);
    });
  });

  group('the placeOfText ladder', () {
    test('empty text names no city and no scope', () {
      final r = Searcher.placeOfText('   ');
      expect(r.city, '');
      expect(r.scope, 'unknown');
    });

    test('a mobile names no city, but a presence sentence does', () {
      final r = Searcher.placeOfText('همراه 09151234567\nانبار ما در بناب');
      expect(r.city, 'بناب');
      expect(r.basis, 'نشانهٔ حضور فروشنده در متن');
      expect(r.scope, 'iran');
    });

    test('a seller abroad resolves with country and scope', () {
      final r = Searcher.placeOfText('دفتر فروش ما در دبی، صادرات روزانه');
      expect(r.city, 'دبی');
      expect(r.country, 'امارات');
      expect(r.scope, 'abroad');
      expect(r.basis, 'نام شهر خارجی در متن');
    });

    test('the written address still beats everything below it', () {
      final r =
          Searcher.placeOfText('آدرس: اصفهان، شهرک صنعتی جی\nدفتر فروش دبی');
      expect(r.city, 'اصفهان');
      expect(r.scope, 'iran');
    });
  });

  group('the source rungs (placeOfSource)', () {
    test('a source name names its city («مشهد فولاد توس»)', () {
      final r =
          Searcher.placeOfSource(name: 'مشهد فولاد توس', contact: '');
      expect(r.city, 'مشهد');
      expect(r.basis, 'نام سایت/کانال');
      expect(r.scope, 'iran');
    });

    test('a foreign city in a channel name is abroad', () {
      final r =
          Searcher.placeOfSource(name: 'کانال آهن دبی', contact: '');
      expect(r.city, 'دبی');
      expect(r.country, 'امارات');
      expect(r.scope, 'abroad');
      expect(r.basis, 'نام شهر خارجی در نام منبع');
    });

    test('a handle names the city when nothing else does', () {
      final r = Searcher.placeOfSource(
          name: 'آهن الات',
          contact: '',
          url: 'instagram:ahanalat.shiraz',
          key: 'instagram:ahanalat.shiraz');
      expect(r.city, 'شیراز');
      expect(r.basis, 'نشانی اینترنتی/شناسه منبع');
      expect(r.scope, 'iran');
    });

    test('a mill path never becomes the seller’s place', () {
      final r = Searcher.placeOfSource(
          name: 'فروشگاه',
          contact: '',
          url: 'https://shop.example/قیمت-میلگرد-نیشابور');
      expect(r.city, '');
      expect(r.scope, 'unknown');
    });

    test('the page ladder beats the name rung', () {
      final r = Searcher.placeOfSource(
          name: 'مشهد فولاد توس',
          contact: 'آدرس: اصفهان، شهرک صنعتی جی');
      expect(r.city, 'اصفهان');
      expect(r.basis, 'آدرس نوشته‌شده در متن');
    });

    test('the full page text is weighed, not only the contact lines', () {
      // P1-1: place of judgment is the whole page, like the server judges it.
      final r = Searcher.placeOfSource(
          name: 'فولاد',
          text: 'میلگرد آجدار ۱۶ و ۱۸\nدفتر و انبار ما در بناب، تلفن همراه\n',
          contact: '');
      expect(r.city, 'بناب');
      expect(r.scope, 'iran');
    });

    test('an empty source is honestly unknown', () {
      final r = Searcher.placeOfSource(name: '', contact: '');
      expect(r.city, '');
      expect(r.scope, 'unknown');
    });
  });

  group('the entry carries its place', () {
    test('country and scope survive the archive round-trip', () {
      final e = FinderEntry(
          url: 'https://t.me/steelshop',
          kind: 'telegram',
          key: 'telegram:steelshop',
          part: 0,
          city: 'دبی',
          cityBasis: 'نام شهر خارجی در متن',
          cityCountry: 'امارات',
          cityScope: 'abroad');
      final back = FinderEntry.fromJson(e.toJson())!;
      expect(back.city, 'دبی');
      expect(back.cityBasis, 'نام شهر خارجی در متن');
      expect(back.cityCountry, 'امارات');
      expect(back.cityScope, 'abroad');
    });

    test('confirm with the full page replaces a serp guess; without it the guess stays', () {
      final state = FinderState();
      state.offer(
          classifyLink('https://t.me/steelshop')!,
          from: 'q',
          depth: 0,
          hinted: true,
          now: 100,
          place: (
            city: 'مشهد',
            basis: 'نشانهٔ حضور فروشنده در متن',
            country: '',
            scope: 'iran'
          ));
      final e = state.entry('telegram:steelshop')!;
      expect(e.city, 'مشهد');
      state.confirm(e,
          name: 'فولاد',
          place: (
            city: 'بناب',
            basis: 'نشانهٔ حضور فروشنده در متن',
            country: '',
            scope: 'iran'
          ));
      expect(e.city, 'بناب');
      state.confirm(e, name: 'فولاد ۲');
      expect(e.city, 'بناب', reason: 'a page that names no city keeps the last known place');
    });
  });

  group('a refusing search page', () {
    test('is left alone on the server scale, not one flat three hours', () {
      expect(challengeRest('ihack', 200, '{not json', 't').$1, 15 * 60);
      expect(challengeRest('ddg', 429, '', 't').$1, 30 * 60);
      expect(challengeRest('ddg', 202, '', 't').$1, 20 * 60);
      expect(challengeRest('ddg', 403, '', 't').$1, 20 * 60);
      expect(challengeRest('ddg', 503, '', 't').$1, 20 * 60);
      expect(challengeRest('bing', 500, '', 't').$1, 8 * 60);
      expect(challengeRest('ihack', 200, '{not json', 't').$2, 'bad_json');
      expect(challengeRest('ddg', 429, '', 't').$2, 'blocked');
      expect(challengeRest('bing', 500, '', 't').$2, 'http_error');
    });
  });
}
