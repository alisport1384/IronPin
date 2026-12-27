import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ironpin/data/controller.dart';
import 'package:ironpin/data/external_scanner.dart';
import 'package:ironpin/data/sources.dart';
import 'package:ironpin/data/store.dart';
import 'package:ironpin/domain/source_finder.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
  });

  test(
      'external scanner fetches Searcher-2 sources, skips unreadable kinds, and normalizes legacy URLs',
      () async {
    Uri? requested;
    final client = MockClient((request) async {
      requested = request.url;
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'format': 'ironpin-sources-v1',
            'epoch': 2,
            'round': 5,
            'sources': [
              {
                'key': 'site:seller.example/prices',
                'url': 'https://seller.example/prices',
                'kind': 'site',
                'part': 0,
                'readable': true,
                'name': 'فولاد نمونه',
                'city': 'تهران',
                'matched_product': 'میلگرد آجدار',
              },
              {
                'key': 'site:local',
                'url': 'http://127.0.0.1/admin',
                'kind': 'site',
                'readable': true,
                'name': 'local',
              },
              {
                'key': 'telegram:steel_ch',
                'url': 'https://t.me/steel_ch',
                'kind': 'telegram',
                'part': 1,
                'readable': true,
                'name': 'کانال فولاد',
                'city': 'مشهد',
              },
              {
                'key': 'instagram:steel_ig',
                'url': 'https://www.instagram.com/steel_ig/',
                'kind': 'instagram',
                'part': 1,
                'readable': false,
                'name': 'اینستاگرام',
                'city': 'تهران',
              },
            ],
          })),
          200,
          headers: {'content-type': 'application/json'});
    });

    final batch = await ExternalScanner.fetchSources(
      client,
      url: 'https://qwen-scanner.qwen-rag.workers.dev/',
    );
    expect(requested?.host, 'qwen-scanner.qwen-rag.workers.dev');
    expect(requested?.path, '/api/sources');
    expect(batch.epoch, 2);
    expect(batch.round, 5);
    expect(batch.totalFromServer, 4);
    expect(batch.sources.map((e) => e.url).toList(), [
      'https://seller.example/prices',
      'https://t.me/s/steel_ch',
    ]);
    expect(batch.sources.first.parser, 'site-table');
    expect(batch.sources.first.matchedProduct, 'میلگرد آجدار');
    expect(batch.sources.last.parser, 'telegram');
    client.close();
  });

  test(
      'external mode refresh fetches server sources and runs Searcher-1 ONLY on those sources',
      () async {
    final store = await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi);
    final requested = <Uri>[];
    final client = MockClient((request) async {
      requested.add(request.url);
      if (request.url.path == '/api/sources') {
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'format': 'ironpin-sources-v1',
              'epoch': 1,
              'round': 1,
              'sources': [
                {
                  'key': 'site:seller.example/prices',
                  'url': 'https://seller.example/prices',
                  'kind': 'site',
                  'part': 0,
                  'readable': true,
                  'name': 'فولاد نمونه',
                  'city': 'تهران',
                },
              ],
            })),
            200,
            headers: {'content-type': 'application/json'});
      }
      if (request.url.toString() == 'https://seller.example/prices') {
        return http.Response.bytes(utf8.encode('''
              <!doctype html>
              <html>
              <head><title>لیست قیمت میلگرد | فولاد نمونه</title></head>
              <body>
                <h2>قیمت میلگرد 16</h2>
                <table>
                  <thead>
                    <tr>
                      <th>محصول</th>
                      <th>کارخانه</th>
                      <th>سایز</th>
                      <th>واحد</th>
                      <th>قیمت (تومان)</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr>
                      <td>میلگرد آجدار</td>
                      <td>اصفهان</td>
                      <td>16</td>
                      <td>کیلوگرم</td>
                      <td>28500</td>
                    </tr>
                  </tbody>
                </table>
              </body>
              </html>
            '''), 200, headers: {'content-type': 'text/html; charset=utf-8'});
      }
      return http.Response('unexpected request', 404);
    });

    final c = MarketController(store, client: SourceClient(client: client));
    c.externalScanMode = true;
    try {
      await c.refresh();
      expect(requested.map((u) => u.toString()).toList(), [
        defaultExternalScannerUrl,
        'https://seller.example/prices',
      ]);
      expect(c.externalTotalSources, 1);
      expect(c.finder.running, isFalse);
      final expectedId =
          'finder-site-${finderHash('https://seller.example/prices')}';
      final saved = await store.latestFor(expectedId);
      expect(saved, isNotEmpty);
      expect(saved.first.amount, 28500);
      expect(saved.first.category, 'میلگرد');
    } finally {
      c.dispose();
      await store.close();
    }
  });

  test('normalizeEndpoint rejects insecure or local endpoints', () {
    for (final url in [
      'http://scanner.example',
      'https://localhost/api/sources',
      'https://127.0.0.1/api/sources',
      'https://192.168.1.2/api/sources',
      'https://user:pass@scanner.example/api/sources',
      'https://scanner.example:8443/api/sources',
    ]) {
      expect(
          () => ExternalScanner.normalizeEndpoint(url), throwsFormatException,
          reason: url);
    }
  });

  test('normalizeEndpoint accepts public HTTPS endpoint', () {
    expect(
      ExternalScanner.normalizeEndpoint('https://scanner.example').toString(),
      'https://scanner.example/api/sources',
    );
  });

  test('default external scanner URL is the workers.dev sources API', () {
    expect(defaultExternalScannerUrl,
        'https://qwen-scanner.qwen-rag.workers.dev/api/sources');
    expect(
      ExternalScanner.normalizeEndpoint(
              'https://qwen-scanner.qwen-rag.workers.dev/')
          .toString(),
      defaultExternalScannerUrl,
    );
    expect(
      ExternalScanner.normalizeEndpoint(defaultExternalScannerUrl).toString(),
      defaultExternalScannerUrl,
    );
  });

  test('resolveExternalScannerUrl migrates only the legacy default server',
      () {
    for (final legacy in [
      '',
      '   ',
      'https://qwen.alisport0.qzz.io/api/sources',
      'https://qwen.alisport0.qzz.io/api/ironpin',
      'https://qwen.alisport0.qzz.io/',
      'https://scanner.example/api/ironpin',
    ]) {
      expect(ExternalScanner.resolveExternalScannerUrl(legacy),
          defaultExternalScannerUrl,
          reason: legacy);
    }
    expect(ExternalScanner.resolveExternalScannerUrl(null),
        defaultExternalScannerUrl);
    for (final custom in [
      'https://qwen-scanner.qwen-rag.workers.dev/api/sources',
      'https://qwen-scanner.qwen-rag.workers.dev/',
      'https://scanner.example/api/sources',
      // A host merely sharing the legacy name as a prefix is not the
      // legacy server and must not be rewritten.
      'https://qwen.alisport0.qzz.io.evil.example/api/sources',
    ]) {
      expect(ExternalScanner.resolveExternalScannerUrl(custom), custom,
          reason: custom);
    }
  });

  test(
      'controller init migrates a saved legacy scanner URL to the new default',
      () async {
    final store = await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi);
    await store.setSettings({
      'finder.enabled': 'false',
      'enabled': jsonEncode(const <String>[]),
      'allRegisteredSourcesEnabledVersion': '4',
      'mashhadSourcesVersion': '072',
      'sourcesVersion': '2',
      'analysisSourcesVersion': '1',
      'sheetSourcesVersion': '1',
      'external.scanner.url':
          'https://qwen.alisport0.qzz.io/api/sources',
    });
    final c = MarketController(store,
        client: SourceClient(
            client: MockClient((_) async => http.Response('', 404))));
    try {
      await c.init();
      expect(c.externalScannerUrl, defaultExternalScannerUrl);
      expect(await store.setting('external.scanner.url'),
          defaultExternalScannerUrl);
    } finally {
      c.dispose();
      await store.close();
    }
  });

  test(
      'planRefreshQueue puts unseen candidates first, skips fresh sources when skipFresh=true, and orders stale oldest-first',
      () {
    final now = DateTime.utc(2026, 11, 23, 12, 0);
    final eps = [
      const SourceEndpoint(
          'fresh', 'تازه', 'https://a.example', 'عمومی', 'site-table', 'تهران'),
      const SourceEndpoint('stale_new', 'قدیمی‌تر', 'https://b.example',
          'عمومی', 'site-table', 'تهران'),
      const SourceEndpoint('stale_old', 'خیلی قدیمی', 'https://c.example',
          'عمومی', 'site-table', 'تهران'),
      const SourceEndpoint('failed', 'خطادار', 'https://d.example', 'عمومی',
          'site-table', 'تهران'),
      const SourceEndpoint('unseen', 'کاندید جدید', 'https://e.example',
          'عمومی', 'site-table', 'تهران'),
    ];
    final sync = <String, Map<String, Object?>>{
      'fresh': {
        'success_at':
            now.subtract(const Duration(minutes: 10)).toIso8601String(),
        'attempted_at':
            now.subtract(const Duration(minutes: 10)).toIso8601String(),
      },
      'stale_new': {
        'success_at':
            now.subtract(const Duration(minutes: 45)).toIso8601String(),
        'attempted_at':
            now.subtract(const Duration(minutes: 45)).toIso8601String(),
      },
      'stale_old': {
        'success_at': now.subtract(const Duration(hours: 3)).toIso8601String(),
        'attempted_at':
            now.subtract(const Duration(hours: 3)).toIso8601String(),
      },
      'failed': {
        'success_at': null,
        'attempted_at':
            now.subtract(const Duration(minutes: 5)).toIso8601String(),
      },
    };

    final smart =
        MarketController.planRefreshQueue(eps, sync, skipFresh: true, now: now);
    expect(smart.skippedFresh, 1);
    expect(smart.queue.map((e) => e.id).toList(),
        ['unseen', 'failed', 'stale_old', 'stale_new']);

    final forced = MarketController.planRefreshQueue(eps, sync,
        skipFresh: false, now: now);
    expect(forced.skippedFresh, 0);
    expect(forced.queue.map((e) => e.id).toList(),
        ['unseen', 'failed', 'stale_old', 'stale_new', 'fresh']);
  });

  test(
      'external refresh (x > 1) skips recently updated sources and prioritizes new ones unless forceAll=true',
      () async {
    final store = await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi);
    var round = 1;
    final hits = <String, int>{};
    const html1 = '''
      <html><body><h2>قیمت میلگرد 16</h2>
      <table><thead><tr><th>محصول</th><th>سایز</th><th>واحد</th><th>قیمت (تومان)</th></tr></thead>
      <tbody><tr><td>میلگرد آجدار</td><td>16</td><td>کیلوگرم</td><td>28500</td></tr></tbody></table>
      </body></html>''';
    const html2 = '''
      <html><body><h2>قیمت تیرآهن 14</h2>
      <table><thead><tr><th>محصول</th><th>سایز</th><th>واحد</th><th>قیمت (تومان)</th></tr></thead>
      <tbody><tr><td>تیرآهن</td><td>14</td><td>کیلوگرم</td><td>31200</td></tr></tbody></table>
      </body></html>''';

    final client = MockClient((request) async {
      final url = request.url.toString();
      hits[url] = (hits[url] ?? 0) + 1;
      if (request.url.path == '/api/sources') {
        final list = [
          {
            'key': 'site:s1.example/p',
            'url': 'https://s1.example/p',
            'kind': 'site',
            'part': 0,
            'readable': true,
            'name': 'فروشنده اول',
            'city': 'تهران',
          },
          if (round >= 2)
            {
              'key': 'site:s2.example/p',
              'url': 'https://s2.example/p',
              'kind': 'site',
              'part': 0,
              'readable': true,
              'name': 'کاندید جدید',
              'city': 'مشهد',
            },
        ];
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'format': 'ironpin-sources-v1',
              'epoch': 1,
              'round': round,
              'sources': list,
            })),
            200,
            headers: {'content-type': 'application/json'});
      }
      if (url == 'https://s1.example/p') {
        return http.Response.bytes(utf8.encode(html1), 200,
            headers: {'content-type': 'text/html; charset=utf-8'});
      }
      if (url == 'https://s2.example/p') {
        return http.Response.bytes(utf8.encode(html2), 200,
            headers: {'content-type': 'text/html; charset=utf-8'});
      }
      return http.Response('not found', 404);
    });

    final c = MarketController(store, client: SourceClient(client: client));
    c.externalScanMode = true;
    try {
      // Round 1: only s1 exists -> fetched once
      await c.refresh();
      expect(hits['https://s1.example/p'], 1);
      expect(hits['https://s2.example/p'], isNull);

      // Round 2 (x > 1): s1 is fresh (< 30 min) so skipped; new s2 is fetched
      round = 2;
      await c.refresh();
      expect(hits['https://s1.example/p'], 1);
      expect(hits['https://s2.example/p'], 1);
      expect(c.refreshSkipped, 1);
      expect(c.refreshTotal, 1);

      // Round 3: both fresh -> skipped quickly unless forceAll=true
      await c.refresh();
      expect(hits['https://s1.example/p'], 1);
      expect(hits['https://s2.example/p'], 1);
      expect(c.refreshSkipped, 2);
      expect(c.refreshBlockedReason, contains('نگه دارید'));

      // Round 4 with forceAll=true -> overwrites both
      await c.refresh(forceAll: true);
      expect(hits['https://s1.example/p'], 2);
      expect(hits['https://s2.example/p'], 2);
      expect(c.refreshSkipped, 0);
    } finally {
      c.dispose();
      await store.close();
    }
  });

  test(
      'skip mode X hours works in server (external) mode: fresh sources skipped, forceAll rescans, X=2h resets',
      () async {
    final store = await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi);
    final hits = <String, int>{};
    const html = '''
      <html><body><h2>قیمت میلگرد 16</h2>
      <table><thead><tr><th>محصول</th><th>سایز</th><th>واحد</th><th>قیمت (تومان)</th></tr></thead>
      <tbody><tr><td>میلگرد آجدار</td><td>16</td><td>کیلوگرم</td><td>28500</td></tr></tbody></table>
      </body></html>''';
    final client = MockClient((request) async {
      final url = request.url.toString();
      if (request.url.path == '/api/sources') {
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'format': 'ironpin-sources-v1',
              'epoch': 1,
              'round': 1,
              'sources': [
                {
                  'key': 'site:s1.srv.example/p',
                  'url': 'https://s1.srv.example/p',
                  'kind': 'site',
                  'part': 0,
                  'readable': true,
                  'name': 'فروشنده اول',
                  'city': 'تهران',
                },
                {
                  'key': 'site:s2.srv.example/p',
                  'url': 'https://s2.srv.example/p',
                  'kind': 'site',
                  'part': 0,
                  'readable': true,
                  'name': 'فروشنده دوم',
                  'city': 'مشهد',
                },
              ],
            })),
            200,
            headers: {'content-type': 'application/json'});
      }
      hits[url] = (hits[url] ?? 0) + 1;
      return http.Response.bytes(utf8.encode(html), 200,
          headers: {'content-type': 'text/html; charset=utf-8'});
    });

    final c = MarketController(store, client: SourceClient(client: client));
    c.externalScanMode = true; // حالت سرور
    try {
      // First refresh scans both.
      await c.refresh();
      expect(hits['https://s1.srv.example/p'], 1);
      expect(hits['https://s2.srv.example/p'], 1);

      // X=2h mode: an immediate refresh skips both, even across a restart of
      // the controller (state lives in persisted settings).
      await c.setSkipScannedMode(true);
      await c.setSkipScannedHours(2);
      await c.refresh();
      expect(hits['https://s1.srv.example/p'], 1);
      expect(hits['https://s2.srv.example/p'], 1);
      expect(c.refreshSkipped, 2);
      expect(c.refreshBlockedReason, contains('2 ساعت'));

      // ForceAll (long-press نوسازی): re-scan everything.
      await c.refresh(forceAll: true);
      expect(hits['https://s1.srv.example/p'], 2);
      expect(hits['https://s2.srv.example/p'], 2);

      // Simulate the passage of X=2 hours: scanning starts over from the
      // first server source, in server order.
      final past =
          DateTime.now().toUtc().subtract(const Duration(hours: 2, minutes: 5));
      for (final k in c.scannedAtMap.keys.toList()) {
        c.scannedAtMap[k] = past;
      }
      await c.refresh();
      expect(c.refreshSkipped, 0);
      expect(hits['https://s1.srv.example/p'], 3);
      expect(hits['https://s2.srv.example/p'], 3);
    } finally {
      c.dispose();
      await store.close();
    }
  });

  test(
      'X-hour skip mode preserves source order, skips scanned sources within X hours, and restarts from first source after X hours',
      () {
    final now = DateTime.utc(2026, 11, 24, 12, 0);
    final eps = [
      for (var i = 1; i <= 4; i++)
        SourceEndpoint('s$i', 'منبع $i', 'https://s$i.example', 'عمومی',
            'site-table', 'تهران'),
    ];
    final scannedAt = <String, DateTime>{
      's1': now.subtract(const Duration(hours: 1)),
      's2': now.subtract(const Duration(hours: 2)),
    };

    // Within X=4h window: s1 & s2 skipped; queue starts from s3, s4 in order.
    final mid = MarketController.planRefreshQueue(
      eps,
      const {},
      skipFresh: true,
      freshWindow: const Duration(hours: 4),
      scannedAt: scannedAt,
      preserveSourceOrder: true,
      now: now,
    );
    expect(mid.skippedFresh, 2);
    expect(mid.queue.map((e) => e.id).toList(), ['s3', 's4']);

    // After X=4h passes for all sources: restarts from the very first source s1.
    final afterX = now.add(const Duration(hours: 3, minutes: 5));
    final expired = MarketController.planRefreshQueue(
      eps,
      const {},
      skipFresh: true,
      freshWindow: const Duration(hours: 4),
      scannedAt: scannedAt,
      preserveSourceOrder: true,
      now: afterX,
    );
    expect(expired.skippedFresh, 0);
    expect(expired.queue.map((e) => e.id).toList(), ['s1', 's2', 's3', 's4']);
  });

  test(
      'X-hour skip mode persists across app restart (close/reopen), skips scanned sources, and resets after X hours',
      () async {
    final store = await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi);
    final sample =
        endpoints.where((e) => e.parser == 'telegram').take(4).toList();
    final hits = <String, int>{};
    var failRemaining = true;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final validTg = '''
      <html><body><div class="tgme_widget_message" data-post="ch/1">
      <div class="tgme_widget_message_text">میلگرد 16 ذوب آهن 30000 تومان هر کیلو</div>
      <a href="https://t.me/s/ch/1"><time datetime="$nowIso">11:30</time></a>
      </div></body></html>''';
    const emptyProse =
        '<html><body><div class="tgme_widget_message" data-post="ch/1">'
        '<div class="tgme_widget_message_text">با سلام، فروشگاه امروز تعطیل است</div>'
        '</div></body></html>';

    SourceEndpoint matchEp(Uri url) => sample.firstWhere(
          (e) {
            final handle = Uri.parse(e.url).pathSegments.last.toLowerCase();
            return url.path.toLowerCase().contains(handle);
          },
          orElse: () => sample.first,
        );

    SourceClient makeClient() => SourceClient(
          client: MockClient((req) async {
            final ep = matchEp(req.url);
            hits[ep.id] = (hits[ep.id] ?? 0) + 1;
            if (failRemaining &&
                (ep.id == sample[2].id || ep.id == sample[3].id)) {
              return http.Response('timeout', 503);
            }
            // ep[0] yields rows, ep[1] yields note (scanned but empty), both count as scanned.
            final body = ep.id == sample[1].id ? emptyProse : validTg;
            return http.Response.bytes(utf8.encode(body), 200,
                headers: {'content-type': 'text/html; charset=utf-8'});
          }),
        );

    await store.setSettings({
      'finder.enabled': 'false',
      'enabled': jsonEncode([for (final e in sample) e.id]),
      'allRegisteredSourcesEnabledVersion': '4',
      'mashhadSourcesVersion': '072',
      'sourcesVersion': '2',
      'analysisSourcesVersion': '1',
      'sheetSourcesVersion': '1',
    });

    final c1 = MarketController(store, client: makeClient());
    try {
      await c1.init();
      await c1.setSkipScannedMode(true);
      await c1.setSkipScannedHours(4);
      // Session 1: ep[0] and ep[1] get scanned; ep[2] and ep[3] fail (simulating interrupted scan).
      await c1.refresh();
      expect(hits[sample[0].id], 1);
      expect(hits[sample[1].id], 1);
      expect(hits[sample[2].id], 1);
      expect(hits[sample[3].id], 1);
    } finally {
      c1.dispose(); // Simulate closing the app
    }

    // Session 2: reopen app with a fresh MarketController on the same DB.
    failRemaining = false;
    final orderSeen = <String>[];
    final c2 = MarketController(
      store,
      client: SourceClient(
        client: MockClient((req) async {
          final ep = matchEp(req.url);
          orderSeen.add(ep.id);
          hits[ep.id] = (hits[ep.id] ?? 0) + 1;
          return http.Response.bytes(utf8.encode(validTg), 200,
              headers: {'content-type': 'text/html; charset=utf-8'});
        }),
      ),
    );
    try {
      await c2.init();
      expect(c2.skipScannedMode, isTrue);
      expect(c2.skipScannedHours, 4);

      // Re-scan within 4 hours: ep[0] and ep[1] are skipped; only ep[2], ep[3] run!
      await c2.refresh();
      expect(c2.refreshSkipped, 2);
      expect(orderSeen.toSet(), {sample[2].id, sample[3].id});
      expect(hits[sample[0].id], 1);
      expect(hits[sample[1].id], 1);

      // Immediate re-scan: all 4 are within 4h -> all skipped instantly, 0 requests.
      orderSeen.clear();
      await c2.refresh();
      expect(c2.refreshSkipped, 4);
      expect(orderSeen, isEmpty);
      expect(c2.refreshBlockedReason,
          contains('${c2.skipScannedHours} ساعت اخیر'));

      // Simulate passing X=4 hours -> scan starts over from the very first source (sample[0])!
      final past =
          DateTime.now().toUtc().subtract(const Duration(hours: 4, minutes: 5));
      for (final e in sample) {
        c2.scannedAtMap[e.id] = past;
      }
      orderSeen.clear();
      await c2.refresh();
      expect(c2.refreshSkipped, 0);
      expect(orderSeen.take(2).toSet(), {sample[0].id, sample[1].id});
      expect(orderSeen.toSet(), {for (final e in sample) e.id});
    } finally {
      c2.dispose();
      await store.close();
    }
  });
}
