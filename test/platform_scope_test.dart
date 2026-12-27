import 'package:flutter_test/flutter_test.dart';
import 'package:ironpin/domain/platform_scope.dart';
import 'package:ironpin/domain/source_finder.dart';

/// The «خارجی / داخلی» axis is about the *platform the advertisement is
/// placed on*, never about where the seller lives — the server's
/// `platform_scope` (qwenscanner `platforms.js`). An Iranian seller on
/// Telegram is foreign; an Eitaa channel run from Dubai is domestic; a code
/// unknown to the table is a website.
void main() {
  group('the platform table', () {
    test('every listed kind classifies to the server’s scope and part', () {
      const expected = {
        'site': ('web', 0),
        'telegram': ('foreign', 1),
        'instagram': ('foreign', 1),
        'whatsapp': ('foreign', 1),
        'eitaa': ('iran', 2),
        'bale': ('iran', 2),
        'rubika': ('iran', 2),
        'soroush': ('iran', 2),
        'igap': ('iran', 2),
        'gap': ('iran', 2),
        'virasty': ('iran', 2),
      };
      for (final e in expected.entries) {
        expect(platformScopeOf(e.key), e.value.$1, reason: e.key);
        expect(platformPartOf(e.key), e.value.$2, reason: e.key);
        expect(platforms[e.key]!.name, isNotEmpty, reason: e.key);
      }
      expect(platformScopeList, ['iran', 'foreign', 'web']);
      expect(platformScopeNames.keys.toSet(), {'iran', 'foreign', 'web'});
    });

    test('an unknown kind is a website — never a guessed messenger', () {
      expect(platformScopeOf('something-new'), 'web');
      expect(platformNameOf('something-new'), '');
      expect(platformPartOf('something-new'), 0);
    });
  });

  group('the three lists of the finder', () {
    test('part 1 is exactly the foreign messengers, part 2 the Iranian ones', () {
      const foreign = {
        't.me': 'https://t.me/steelparts',
        'telegram.me': 'https://telegram.me/steelparts',
        'instagram.com': 'https://instagram.com/steelparts',
        'whatsapp.com': 'https://whatsapp.com/channel/1234567890ABCDEfgh',
      };
      for (final e in foreign.entries) {
        final link = classifyLink(e.value);
        expect(link, isNotNull, reason: e.key);
        expect(link!.part, FinderPart.social, reason: e.key);
        expect(link.platformScope, 'foreign', reason: e.key);
      }
      for (final host in [
        'eitaa.com', 'ble.ir', 'rubika.ir', 'splus.ir', 'igap.net', 'gap.im',
        'virasty.com', 'virasty.ir',
      ]) {
        expect(classifyLink('https://$host/someone')!.part,
            FinderPart.domestic,
            reason: host);
        expect(classifyLink('https://$host/someone')!.platformScope, 'iran');
      }
      final site = classifyLink('https://example.ir/price')!;
      expect(site.part, FinderPart.sites);
      expect(site.platformScope, 'web');
    });

    test('virasty is recognized as an Iranian platform, listed but unreadable', () {
      final link = classifyLink('https://virasty.com/steel')!;
      expect(link.kind, 'virasty');
      expect(link.platformName, 'ویراستی');
      expect(link.readable, false);
    });
  });

  group('the entry carries the axis', () {
    FinderEntry entry(String url) => FinderEntry(
        url: url,
        kind: classifyLink(url)!.kind,
        key: classifyLink(url)!.key,
        part: classifyLink(url)!.part);

    test('scope and names come from the kind — property of the platform', () {
      expect(entry('https://t.me/steel').platformScope, 'foreign');
      expect(entry('https://t.me/steel').platformName, 'تلگرام');
      expect(entry('https://t.me/steel').platformScopeName, 'پیام‌رسان خارجی');
      expect(entry('https://eitaa.com/steel').platformScope, 'iran');
      expect(entry('https://eitaa.com/steel').platformScopeName,
          'پیام‌رسان ایرانی');
      expect(entry('https://example.ir/').platformScope, 'web');
      expect(entry('https://example.ir/').platformScopeName, 'وب‌سایت');
    });

    test('the scope never leaks into the stored archive as a guess', () {
      // platformScope is derived, never stored — old archives keep working.
      final json = entry('https://t.me/steel').toJson();
      expect(json.containsKey('ps'), false);
      final back = FinderEntry.fromJson(json)!;
      expect(back.platformScope, 'foreign');
    });
  });
}
