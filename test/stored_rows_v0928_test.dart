// v0.9.28 — stored rows must accumulate, and the header must count what is
// really stored.
//
// Before the fix, a channel read with no "older" anchor (short preview) or a
// read that reached the end of the window was treated as COMPLETE, so
// `saveSnapshot(replaceMissing: true)` switched off every earlier in-window row
// of that channel, and the header (active rows only) fell after a few days of
// refreshes although nothing had been deleted.
//
// These tests drive the real chain the refresh runs:
// SourceClient.fetch -> Searcher.process -> MarketStore.saveSnapshot.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ironpin/data/sources.dart';
import 'package:ironpin/data/store.dart';
import 'package:ironpin/domain/market.dart';
import 'package:ironpin/domain/searcher.dart';

String _jalali(DateTime d) {
  final j =
      Jalali.fromDateTime(d.toUtc().add(const Duration(hours: 3, minutes: 30)));
  return '${j.year}/${j.month.toString().padLeft(2, '0')}/'
      '${j.day.toString().padLeft(2, '0')}';
}

/// One public post, in the markup the existing channel tests use.
String _post(int id, DateTime day, int size, int price) =>
    '<article><p>${_jalali(day)}</p><p>میلگرد $size : $price تومان هر کیلو</p>'
    '<a href="/s/steel/$id">10:30</a></article>';

Future<int> _count(MarketStore s, String sql) async =>
    Sqflite.firstIntValue(await s.db.rawQuery(sql)) ?? 0;

/// One refresh of one source, exactly as `_refreshExternal` performs it.
Future<bool> _scan(MarketStore store, SourceEndpoint e, String body,
    {int windowDays = 30}) async {
  final client = SourceClient(
      client:
          MockClient((_) async => http.Response.bytes(utf8.encode(body), 200)));
  final fetched = await client.fetch(e, windowDays: windowDays);
  final found =
      Searcher.process(fetched, now: DateTime.now(), windowDays: windowDays);
  if (found.quotes.isNotEmpty) {
    await store.saveSnapshot(e.id, found.quotes,
        replaceMissing: client.complete[e.id] ?? false);
  }
  final complete = client.complete[e.id] ?? false;
  client.close();
  return complete;
}

void main() {
  late MarketStore store;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    store = await MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi);
  });
  tearDown(() async => store.close());

  test(
      'a short channel preview (no "older" anchor) merges: earlier in-window '
      'rows stay active and the stored count only grows', () async {
    final now = DateTime.now().toUtc();
    const e = SourceEndpoint('public-eitaa-steel', 'آهن',
        'https://eitaa.com/steel', 'عمومی', 'eitaa', 'نامشخص');

    // Day 1: the preview shows 5 posts, 5 sizes, all within 10 days.
    final day1 = [
      for (var i = 0; i < 5; i++)
        _post(100 + i, now.subtract(Duration(days: 10 - i)), 10 + 2 * i,
            120000 + i)
    ].join();
    expect(await _scan(store, e, day1), isFalse,
        reason: 'a channel read is never a complete catalogue');
    expect((await store.latest()).length, 5);

    // Day 2: the preview shows only the 2 newest posts.
    final day2 = [
      _post(200, now.subtract(const Duration(days: 1)), 22, 130000),
      _post(201, now, 24, 131000),
    ].join();
    expect(await _scan(store, e, day2), isFalse);

    expect((await store.latest()).length, 7, reason: 'was 2 before v0.9.28');
    expect(await store.latestCount(), 7);
    expect(
        await _count(store, 'SELECT COUNT(*) FROM latest WHERE active=0'), 0);
    expect(await store.historyCount(), 7);
  });

  test(
      'rows that age past the window are not switched off by a later read '
      '(the window filters what is shown, it does not discard stored rows)',
      () async {
    final now = DateTime.now().toUtc();
    const e = SourceEndpoint('public-eitaa-old', 'آهن', 'https://eitaa.com/old',
        'عمومی', 'eitaa', 'نامشخص');
    // 4 posts 26..29 days old. "3 days later" is the same page read with a
    // window 3 days shorter: the same cut-off as now+3d with windowDays=30.
    final page = [
      for (var i = 0; i < 4; i++)
        _post(300 + i, now.subtract(Duration(days: 29 - i)), 10 + 2 * i,
            120000 + i)
    ].join();
    await _scan(store, e, page);
    expect((await store.latest()).length, 4);

    await _scan(store, e, page + _post(400, now, 30, 140000), windowDays: 27);
    expect((await store.latest()).length, 5, reason: 'was 2 before v0.9.28');
    expect(await store.latestCount(), 5);
  });

  test('the same post read again does not duplicate rows', () async {
    final now = DateTime.now().toUtc();
    const e = SourceEndpoint('public-eitaa-same', 'آهن',
        'https://eitaa.com/same', 'عمومی', 'eitaa', 'نامشخص');
    final page = _post(500, now, 16, 125000);
    await _scan(store, e, page);
    await _scan(store, e, page);
    await _scan(store, e, page);
    expect((await store.latest()).length, 1);
    expect(await store.latestCount(), 1);
    expect(await store.historyCount(), 1);
  });

  test(
      'a one-page table source keeps catalogue semantics, and latestCount '
      'still counts the row that left the catalogue', () async {
    Quote q(String id, double price) => Quote(
        id: id,
        endpoint: 'site',
        seller: 'test',
        title: 'میلگرد',
        category: 'میلگرد',
        unit: 'kg',
        amount: price,
        sourceUrl: 'https://example.com',
        sourceDateRaw: '2026-11-05T08:00:00Z',
        fetchedAt: DateTime.utc(2026, 11, 5, 9));
    await store.saveSnapshot('site', [q('a', 100), q('b', 200)]);
    await store.saveSnapshot('site', [q('a', 105)]);
    expect((await store.latest()).length, 1, reason: 'current catalogue');
    expect(await store.latestCount(), 2, reason: 'nothing was deleted');
    expect((await store.history('b')).single.amount, 200);
  });
}
