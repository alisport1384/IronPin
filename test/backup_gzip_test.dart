import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ironpin/data/backup.dart';
import 'package:ironpin/data/store.dart';
import 'package:ironpin/domain/market.dart';
import 'package:ironpin/domain/money.dart';
import 'package:ironpin/domain/price_range.dart';

final now = DateTime.utc(2026, 11, 6, 12);

Quote offer(String id, double amount) => Quote(
      id: id,
      endpoint: 'e',
      seller: 'الف',
      title: 'ورق سیاه',
      category: 'ورق',
      brand: 'مبارکه',
      thickness: '3',
      dimensions: '1000×2000',
      grade: 'ST37',
      unit: 'kg',
      currency: 'تومان',
      amount: amount,
      pieceKg: null,
      lengthM: null,
      tax: 'بدون مالیات',
      sourceDateRaw: '2026-11-06T08:00:00Z',
      sourceUrl: 'https://example.com/prices',
      fetchedAt: now,
      details: const {},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late Directory dir;
  late MarketStore source;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ironpin-backup-gzip-test-');
    source = await MarketStore.open(
        dbPath: '${dir.path}/source.db', factory: databaseFactoryFfi);
    await source.saveSnapshot('e', [offer('a', 100), offer('retired', 200)]);
    await source.saveSnapshot('e', [offer('a', 110)]);
    await source.setSetting('enabled', '["e"]');
    await source.setSetting('customPreference', 'بله');
  });

  tearDown(() async {
    await source.close();
    await dir.delete(recursive: true);
  });

  test('export to a .gz destination is gzip and round-trips identically',
      () async {
    final gz = File('${dir.path}/backup.ironpin.jsonl.gz');
    await MarketBackup(source).write(gz);

    // Magic bytes and a size smaller than the plain export of the same data.
    final head = await gz.openRead(0, 2).expand((c) => c).take(2).toList();
    expect(head, [0x1f, 0x8b]);
    final plain = File('${dir.path}/backup.plain.jsonl');
    await MarketBackup(source).write(plain);
    expect(await gz.length(), lessThan(await plain.length()));

    final target = await MarketStore.open(
        dbPath: '${dir.path}/target.db', factory: databaseFactoryFfi);
    try {
      final result = await MarketBackup(target).merge(gz);
      expect(result.latest, 2);
      expect(result.history, 3);
      expect((await target.db.query('latest')).length, 2);
      expect((await target.latest()).single.amount, 110);
      expect(await target.setting('customPreference'), 'بله');
    } finally {
      await target.close();
    }
  });

  test('a plain .jsonl export still merges (old user backups keep working)',
      () async {
    final plain = File('${dir.path}/backup.jsonl');
    await MarketBackup(source).write(plain);

    final target = await MarketStore.open(
        dbPath: '${dir.path}/target.db', factory: databaseFactoryFfi);
    try {
      final result = await MarketBackup(target).merge(plain);
      expect(result.latest, 2);
      expect(result.history, 3);
    } finally {
      await target.close();
    }
  });

  test('a corrupt gzip backup is rejected, nothing is restored', () async {
    final gz = File('${dir.path}/backup.ironpin.jsonl.gz');
    await MarketBackup(source).write(gz);
    final bytes = await gz.readAsBytes();
    // Flip a byte inside the compressed payload.
    bytes[bytes.length ~/ 2] ^= 0xff;
    await gz.writeAsBytes(bytes);

    final target = await MarketStore.open(
        dbPath: '${dir.path}/target.db', factory: databaseFactoryFfi);
    try {
      await expectLater(MarketBackup(target).merge(gz), throwsA(anything));
      expect((await target.db.query('latest')).length, 0);
    } finally {
      await target.close();
    }
  });

  test('dropping the end record makes a gzip backup unreadable', () async {
    final gz = File('${dir.path}/backup.ironpin.jsonl.gz');
    await MarketBackup(source).write(gz);
    final plain = gzip.decode(await gz.readAsBytes());
    final lines = utf8.decode(plain).trimRight().split('\n')..removeLast();
    await gz.writeAsBytes(gzip.encode(utf8.encode('${lines.join('\n')}\n')));

    final target = await MarketStore.open(
        dbPath: '${dir.path}/target.db', factory: databaseFactoryFfi);
    try {
      await expectLater(MarketBackup(target).merge(gz),
          throwsA(isA<FormatException>()));
      expect((await target.db.query('latest')).length, 0);
    } finally {
      await target.close();
    }
  });
}
