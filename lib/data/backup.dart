import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import '../domain/market.dart';
import '../domain/source_finder.dart';
import 'app_logger.dart';
import 'source_finder_io.dart';
import 'sources.dart';
import 'store.dart';

const _tables = ['latest', 'history', 'settings', 'sync'];
const _channel = MethodChannel('ir.ironpin/storage');

class BackupResult {
  final int latest, history, settings, sync, skipped;

  /// Row counts the file declares in its own end record — read before merging,
  /// so the result can say what the file *has*, even when none of it was added.
  final int? fileLatest, fileHistory;
  const BackupResult(this.latest, this.history, this.settings, this.sync,
      this.skipped,
      {this.fileLatest, this.fileHistory});

  /// True when the file itself declares no price rows at all (a fresh phone's
  /// export): settings only. Known counts are required — an unreadable file
  /// never claims "no rows".
  bool get fileHasNoRows =>
      fileLatest != null && fileHistory != null && fileLatest! + fileHistory! == 0;
}

/// A streaming, versioned JSON-lines backup. A final count + FNV-1a checksum
/// detects truncation/accidental damage, NOT authenticity or a digital signature.
class MarketBackup {
  final MarketStore store;
  MarketBackup(this.store);

  Future<String?> exportToPicker() async {
    final dir = await _channel.invokeMethod<String>('backupDirectory');
    if (dir == null) {
      throw const FileSystemException('Backup directory unavailable');
    }
    final file = File(
        '$dir/export-${DateTime.now().microsecondsSinceEpoch}.ironpin.jsonl.gz');
    try {
      await write(file);
      return await _channel.invokeMethod<String>('exportBackup', {
        'path': file.path,
        'name':
            'IronPin-${DateTime.now().toUtc().toIso8601String().replaceAll(':', '-')}.ironpin.jsonl.gz'
      });
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  Future<BackupResult?> importFromPicker({bool restoreSettings = false}) async {
    final filePath = await _channel.invokeMethod<String>('importBackup');
    if (filePath == null) return null;
    final file = File(filePath);
    try {
      return await merge(file, restoreSettings: restoreSettings);
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  /// A destination whose name ends in `.gz` is gzip-compressed; anything else
  /// keeps the plain NDJSON layout. The payload (line format and FNV-1a
  /// checksum) is identical either way — only the container changes.
  Future<void> write(File file) async {
    final compress = file.path.toLowerCase().endsWith('.gz');
    var checksum = 2166136261;
    final counts = {for (final t in _tables) t: 0};
    final payload = StreamController<List<int>>();
    final sink = file.openWrite();
    final writing = (compress
            ? payload.stream.transform(gzip.encoder)
            : payload.stream)
        .pipe(sink);
    Future<void> emit(List<Map<String, Object?>> records) async {
      final encoded =
          await compute(_encodeChunk, {'rows': records, 'checksum': checksum});
      checksum = encoded['checksum'] as int;
      payload.add(utf8.encode(encoded['text'] as String));
    }

    try {
      await emit([
        {
          'format': 'IronPin-backup',
          'version': 1,
          'schema': 3,
          'createdAt': DateTime.now().toUtc().toIso8601String()
        }
      ]);
      await store.db.transaction((tx) async {
        for (final table in _tables) {
          final key = table == 'history'
              ? 'seq'
              : table == 'settings'
                  ? 'key'
                  : table == 'sync'
                      ? 'endpoint'
                      : 'id';
          Object? after;
          while (true) {
            final rows = await tx.query(table,
                where: after == null ? null : '$key>?',
                whereArgs: after == null ? null : [after],
                orderBy: key,
                limit: 200);
            if (rows.isEmpty) break;
            await emit([
              for (final row in rows) {'table': table, 'row': row}
            ]);
            counts[table] = counts[table]! + rows.length;
            after = rows.last[key];
          }
        }
      });
      payload.add(utf8.encode('${jsonEncode({
            'end': true,
            'counts': counts,
            'algorithm': 'fnv1a32',
            'checksum': checksum.toRadixString(16).padLeft(8, '0')
          })}\n'));
      await AppLogger.instance
          .record('backup', 'export_prepared', {'rows': counts});
    } finally {
      await payload.close();
      await writing;
    }
  }

  static Future<bool> _isGzipFile(File file) async {
    RandomAccessFile? raf;
    try {
      raf = await file.open();
      if (await raf.length() < 2) return false;
      final bytes = await raf.read(2);
      return bytes.length == 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;
    } catch (_) {
      return false;
    } finally {
      await raf?.close();
    }
  }

  static Stream<List<int>> _rawBackupBytes(File file) async* {
    if (await _isGzipFile(file)) {
      yield* file.openRead().transform(gzip.decoder);
    } else {
      yield* file.openRead();
    }
  }

  static ({int latest, int history})? _parseEndRecord(String? last) {
    if (last == null) return null;
    try {
      final record = jsonDecode(last);
      if (record is! Map || record['end'] != true) return null;
      final counts = record['counts'];
      if (counts is! Map) return null;
      final latest = counts['latest'], history = counts['history'];
      if (latest is! int || history is! int) return null;
      return (latest: latest, history: history);
    } catch (_) {
      return null;
    }
  }

  /// The row counts an exported file declares in its own end record — the last
  /// non-empty line — read from a bounded tail window so a huge backup costs
  /// one seek instead of a full parse. Compressed (`.gz`) files are decoded
  /// once and keep only the last line. Returns null for anything that is not a
  /// readable end record; it never guesses a number.
  static Future<({int latest, int history})?> _tailCounts(File file) async {
    try {
      if (await _isGzipFile(file)) {
        String? last;
        await for (final line in _boundedLines(file)) {
          last = line;
        }
        return _parseEndRecord(last?.trim());
      }
      final len = await file.length();
      if (len == 0) return null;
      // One record never exceeds 2 MB and the end record is a single line, so
      // a 1 MB window is enough even when the file ends with a newline (the
      // bytes after the last '\n' are empty and skipped below).
      const window = 1024 * 1024;
      final start = len > window ? len - window : 0;
      final raf = await file.open();
      try {
        await raf.setPosition(start);
        final bytes = await raf.read(len - start);
        final text = utf8.decode(bytes, allowMalformed: true);
        String? last;
        for (final line in text.split('\n')) {
          final trimmed = line.trim();
          if (trimmed.isNotEmpty) last = trimmed;
        }
        return _parseEndRecord(last);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return null;
    }
  }

  Future<BackupResult> merge(File file, {bool restoreSettings = false}) async {
    // What the file says it holds, read before anything is written — the
    // result must be able to name a rowless file even when its rows (there
    // are none) add nothing.
    final declared = await _tailCounts(file);
    final result = await store.db.transaction((tx) async {
      final existing = <String, Map<String, Object?>>{};
      // Lightweight date/identity summaries; heavy JSON parsing is off-thread.
      String? after;
      while (true) {
        final rows = await tx.query('latest',
            where: after == null ? null : 'id>?',
            whereArgs: after == null ? null : [after],
            orderBy: 'id',
            limit: 200);
        if (rows.isEmpty) break;
        existing.addAll(await compute(_latestSummaries, rows));
        after = rows.last['id'] as String;
      }
      final settings = {
        for (final r in await tx.query('settings'))
          r['key'] as String: r['value'] as String
      };
      final sync = {
        for (final r in await tx.query('sync')) r['endpoint'] as String: r
      };
      final before = Sqflite.firstIntValue(
          await tx.rawQuery('SELECT COUNT(*) FROM history'))!;
      final seen = {for (final t in _tables) t: 0};
      var checksum = 2166136261, header = false, ended = false;
      var addedLatest = 0, addedSettings = 0, addedSync = 0, skipped = 0;
      var sawFinderLists = false;
      Set<String>? backupEnabledSet;
      Future<void> apply(List<String> lines) async {
        final parsed =
            await compute(_parseChunk, {'lines': lines, 'checksum': checksum});
        final oldChecksum = checksum;
        checksum = parsed['checksum'] as int;
        var runningChecksum = oldChecksum;
        final batch = tx.batch();
        final records = parsed['records'] as List<Map<String, dynamic>>;
        for (var i = 0; i < records.length; i++) {
          final record = records[i];
          if (ended) {
            throw const FormatException('رکورد پس از پایان بکاپ مجاز نیست.');
          }
          if (record['end'] == true) {
            if (!header ||
                record['algorithm'] != 'fnv1a32' ||
                record['checksum'] !=
                    runningChecksum.toRadixString(16).padLeft(8, '0') ||
                !mapEquals(
                    Map<String, dynamic>.from(record['counts'] as Map), seen)) {
              throw const FormatException(
                  'جمع کنترلی یا شمارش رکوردهای بکاپ معتبر نیست.');
            }
            ended = true;
            continue;
          }
          // Worker supplies the checksum at each boundary, without main-thread UTF-8 work.
          runningChecksum = (parsed['checksums'] as List<int>)[i];
          if (!header) {
            if (record['format'] != 'IronPin-backup' ||
                record['version'] != 1 ||
                record['schema'] != 3) {
              throw const FormatException(
                  'قالب یا نسخه بکاپ پشتیبانی نمی‌شود.');
            }
            header = true;
            continue;
          }
          final table = record['table'] as String;
          final row = Map<String, Object?>.from(record['row'] as Map);
          seen[table] = seen[table]! + 1;
          switch (table) {
            case 'history':
              row.remove('seq');
              batch.rawInsert(
                  'INSERT INTO history(id,captured_at,signature,payload,market_at) '
                  'SELECT ?,?,?,?,? WHERE NOT EXISTS '
                  '(SELECT 1 FROM history WHERE id=? AND captured_at=? AND signature=?)',
                  [
                    row['id'],
                    row['captured_at'],
                    row['signature'],
                    row['payload'],
                    row['market_at'],
                    row['id'],
                    row['captured_at'],
                    row['signature']
                  ]);
            case 'latest':
              final id = row['id'] as String;
              final summary =
                  Map<String, Object?>.from(record['summary'] as Map);
              final old = existing[id];
              if (old == null) {
                batch.insert('latest', row);
                existing[id] = summary;
                addedLatest++;
              } else if (old['endpoint'] == summary['endpoint'] &&
                  _newer(summary, old)) {
                row['active'] =
                    (old['active'] == 1 || row['active'] == 1) ? 1 : 0;
                batch.update('latest', row, where: 'id=?', whereArgs: [id]);
                existing[id] = {...summary, 'active': row['active']};
                addedLatest++;
              } else {
                skipped++;
              }
            case 'settings':
              final key = row['key'] as String;
              final val = row['value'] as String;
              if (key == 'enabled') {
                backupEnabledSet =
                    (jsonDecode(val) as List).cast<String>().toSet();
              }
              if (key.startsWith('finder.list.')) {
                sawFinderLists = true;
              }
              if (!settings.containsKey(key)) {
                batch.insert('settings', row);
                settings[key] = val;
                addedSettings++;
              } else if (key == 'discoveredSources') {
                final current =
                    (jsonDecode(settings[key]!) as List).cast<Map>();
                final urls = current.map((e) => e['url']).toSet();
                final incoming = (jsonDecode(val) as List).cast<Map>();
                final joined = [
                  ...current,
                  ...incoming.where((e) => urls.add(e['url']))
                ];
                if (joined.length > 60) {
                  throw const FormatException(
                      'ظرفیت منابع افزوده‌شده بیش از ۶۰ کانال است.');
                }
                if (joined.length > current.length) {
                  settings[key] = jsonEncode(joined);
                  batch.update('settings', {'value': settings[key]},
                      where: 'key=?', whereArgs: [key]);
                  addedSettings++;
                } else {
                  skipped++;
                }
              } else if (FinderState.backupKeys.contains(key) &&
                  settings[key] != val) {
                // هوش جستجوگر ۲ state (including its ON/OFF switch, queue,
                // lists and seen links) must load back on every import,
                // checkbox or not — otherwise an initialized phone could never
                // receive the searcher's complete state from a file.
                batch.update('settings', {'value': val},
                    where: 'key=?', whereArgs: [key]);
                settings[key] = val;
                addedSettings++;
              } else if (restoreSettings &&
                  !{
                    'autoRefresh',
                    'lastRefresh',
                    'retentionMonth',
                    'sourcesVersion',
                    'analysisSourcesVersion',
                    'sheetSourcesVersion',
                    'allRegisteredSourcesEnabledVersion'
                  }.contains(key) &&
                  settings[key] != val) {
                batch.update('settings', {'value': val},
                    where: 'key=?', whereArgs: [key]);
                settings[key] = val;
                addedSettings++;
              } else {
                skipped++;
              }
            case 'sync':
              final id = row['endpoint'] as String;
              if (!sync.containsKey(id)) {
                batch.insert('sync', row);
                sync[id] = row;
                addedSync++;
              } else {
                skipped++;
              }
          }
        }
        await batch.commit(noResult: true);
      }

      var lines = <String>[];
      var bufferedChars = 0;
      await for (final line in _boundedLines(file)) {
        if (line.length > 2 * 1024 * 1024) {
          throw const FormatException('یک رکورد بکاپ بیش از حد بزرگ است.');
        }
        if (line.isEmpty) {
          throw const FormatException('رکورد خالی در بکاپ وجود دارد.');
        }
        lines.add(line);
        bufferedChars += line.length;
        if (lines.length >= 100 || bufferedChars >= 512 * 1024) {
          await apply(lines);
          lines = [];
          bufferedChars = 0;
        }
      }
      if (lines.isNotEmpty) await apply(lines);
      if (!header || !ended) {
        throw const FormatException(
            'فایل بکاپ ناقص است. هیچ داده‌ای بازیابی نشد.');
      }
      // When importing into an already initialized phone with default merge
      // (restoreSettings == false), accepted هوش جستجوگر ۲ sources carried in
      // `finder.list.*` already have `applied == true` from the source phone,
      // so `takeUnapplied()` would not re-enable them unless merged into
      // `enabled` here. Explicit OFF choices in the backup's `enabled` are
      // respected when present.
      if (!restoreSettings && sawFinderLists && settings.containsKey('enabled')) {
        final restored = FinderState.fromSettings(settings);
        final acceptedIds = <String>[];
        for (final entry in restored.entries) {
          if (entry.handoff != 'accepted') continue;
          final id = finderEndpointOf(entry)?.id;
          if (id == null) continue;
          if (backupEnabledSet == null || backupEnabledSet!.contains(id)) {
            acceptedIds.add(id);
          }
        }
        if (acceptedIds.isNotEmpty) {
          final current = (jsonDecode(settings['enabled']!) as List)
              .cast<String>();
          final knownIds = current.toSet();
          final extra = acceptedIds.where(knownIds.add).toList();
          if (extra.isNotEmpty) {
            final joined = [...current, ...extra];
            if (joined.length > 1200) {
              throw const FormatException('تنظیم منابع فعال معتبر نیست.');
            }
            settings['enabled'] = jsonEncode(joined);
            await tx.update('settings', {'value': settings['enabled']},
                where: 'key=?', whereArgs: ['enabled']);
          }
        }
      }
      final afterCount = Sqflite.firstIntValue(
          await tx.rawQuery('SELECT COUNT(*) FROM history'))!;
      final addedHistory = afterCount - before;
      skipped += seen['history']! - addedHistory;
      // Even an older backup cannot re-enable network auto-refresh.
      await tx.insert('settings', {'key': 'autoRefresh', 'value': 'false'},
          conflictAlgorithm: ConflictAlgorithm.replace);
      return BackupResult(
          addedLatest, addedHistory, addedSettings, addedSync, skipped,
          fileLatest: declared?.latest, fileHistory: declared?.history);
    });
    await AppLogger.instance.record('backup', 'import_merged', {
      'latest': result.latest,
      'history': result.history,
      'settings': result.settings,
      'sync': result.sync,
      'skipped': result.skipped
    });
    return result;
  }
}

bool _newer(Map<String, Object?> a, Map<String, Object?> b) {
  final dateA = a['market'] as String?, dateB = b['market'] as String?;
  if (dateA != dateB) {
    if (dateA == null) return false;
    if (dateB == null) return true;
    return dateA.compareTo(dateB) > 0;
  }
  return (a['fetched'] as String).compareTo(b['fetched'] as String) > 0;
}

Map<String, Object?> _summary(Quote q, Object? active) => {
      'endpoint': q.endpoint,
      'active': active,
      'market': q.marketAt?.toUtc().toIso8601String(),
      'fetched': q.fetchedAt.toUtc().toIso8601String()
    };
Map<String, Map<String, Object?>> _latestSummaries(
        List<Map<String, Object?>> rows) =>
    {
      for (final r in rows)
        r['id'] as String: _summary(
            Quote.fromJson(jsonDecode(r['payload'] as String)), r['active'])
    };
int _checksum(int state, String line) {
  for (final b in utf8.encode('$line\n')) {
    state = ((state ^ b) * 16777619) & 0xffffffff;
  }
  return state;
}

Map<String, Object> _encodeChunk(Map<String, Object> input) {
  var checksum = input['checksum'] as int;
  final text = StringBuffer();
  for (final r in input['rows'] as List<Map<String, Object?>>) {
    if (r.containsKey('table')) _validateRecord(Map<String, dynamic>.from(r));
    final line = jsonEncode(r);
    if (utf8.encode(line).length > 2 * 1024 * 1024) {
      throw const FormatException('یک رکورد بکاپ بیش از حد بزرگ است.');
    }
    checksum = _checksum(checksum, line);
    text.writeln(line);
  }
  final value = text.toString();
  return {'text': value, 'checksum': checksum};
}

Map<String, Object> _parseChunk(Map<String, Object> input) {
  var checksum = input['checksum'] as int;
  final records = <Map<String, dynamic>>[], checksums = <int>[];
  for (final line in input['lines'] as List<String>) {
    final r = Map<String, dynamic>.from(jsonDecode(line) as Map);
    if (r['end'] != true) checksum = _checksum(checksum, line);
    checksums.add(checksum);
    if (r.containsKey('table')) _validateRecord(r);
    records.add(r);
  }
  return {'records': records, 'checksum': checksum, 'checksums': checksums};
}

void _validateRecord(Map<String, dynamic> record) {
  final table = record['table'];
  if (!_tables.contains(table)) {
    throw const FormatException('جدول ناشناخته در بکاپ.');
  }
  final row = Map<String, dynamic>.from(record['row'] as Map);
  void text(String k, {int max = 4096, bool nullable = false}) {
    final value = row[k];
    if (nullable && value == null) return;
    if (value is! String || value.length > max || value.contains('\u0000')) {
      throw FormatException('فیلد $k معتبر نیست.');
    }
  }

  void date(String k, {bool nullable = false}) {
    text(k, max: 50, nullable: nullable);
    if (nullable && row[k] == null) return;
    if (DateTime.tryParse(row[k] as String) == null) {
      throw const FormatException('تاریخ ثبت معتبر نیست.');
    }
    row[k] = DateTime.parse(row[k] as String).toUtc().toIso8601String();
  }

  switch (table) {
    case 'latest':
    case 'history':
      text('id', max: 512);
      text('payload', max: 1024 * 1024);
      if (utf8.encode(row['payload'] as String).length > 1024 * 1024) {
        throw const FormatException('payload کالای بکاپ بیش از حد بزرگ است.');
      }
      final json = Map<String, dynamic>.from(jsonDecode(row['payload']) as Map);
      // Missing currency must never become Quote's legacy default of toman.
      for (final k in [
        'id',
        'endpoint',
        'seller',
        'title',
        'category',
        'unit',
        'currency',
        'sourceUrl',
        'fetchedAt'
      ]) {
        if (json[k] is! String || (json[k] as String).length > 4096) {
          throw FormatException('فیلد کالا $k ناقص است.');
        }
      }
      if (json['details'] is! Map ||
          !(json['details'] as Map)
              .entries
              .every((e) => e.key is String && e.value is String)) {
        throw const FormatException('جزئیات کالا معتبر نیست.');
      }
      for (final k in ['amount', 'pieceKg', 'lengthM', 'areaM2']) {
        final v = json[k];
        if (v != null && (v is! num || !v.isFinite || v <= 0)) {
          throw const FormatException('عدد کالای بکاپ معتبر نیست.');
        }
      }
      final q = Quote.fromJson(json);
      final uri = Uri.tryParse(q.sourceUrl);
      if (q.sourceUrl.isNotEmpty &&
          (uri == null ||
              !['https', 'http'].contains(uri.scheme) ||
              uri.host.isEmpty ||
              uri.userInfo.isNotEmpty)) {
        throw const FormatException('پیوند منبع معتبر نیست.');
      }
      if (q.id != row['id']) {
        throw const FormatException('شناسه کالا ناسازگار است.');
      }
      if (table == 'latest') {
        text('endpoint', max: 512);
        if (row['endpoint'] != q.endpoint || ![0, 1].contains(row['active'])) {
          throw const FormatException('وضعیت کالای جاری ناسازگار است.');
        }
        record['summary'] = _summary(q, row['active']);
        record['row'] = {
          for (final k in ['id', 'endpoint', 'payload', 'active']) k: row[k]
        };
      } else {
        date('captured_at');
        if (row['captured_at'] != q.fetchedAt.toUtc().toIso8601String()) {
          throw const FormatException('زمان ثبت کالا ناسازگار است.');
        }
        record['row'] = {
          'id': q.id,
          'captured_at': row['captured_at'],
          'signature': q.signature,
          'payload': row['payload'],
          'market_at': q.marketAt?.toUtc().toIso8601String()
        };
      }
    case 'settings':
      text('key', max: 200);
      text('value', max: 200000);
      final key = row['key'], value = row['value'] as String;
      if (key == 'enabled') {
        final list = jsonDecode(value);
        // Curated routes, channels added by hand or seen in posts, and
        // accepted sources from هوش جستجوگر ۲ across merged backups.
        if (list is! List ||
            list.length > 1200 ||
            !list.every((e) => e is String && e.length <= 512)) {
          throw const FormatException('تنظیم منابع فعال معتبر نیست.');
        }
      }
      if (key == 'finder.enabled' && !['true', 'false'].contains(value)) {
        throw const FormatException('تنظیم هوش جستجوگر ۲ معتبر نیست.');
      }
      if (key == 'finder.meta') {
        final meta = jsonDecode(value);
        if (meta is! Map) {
          throw const FormatException('فراداده هوش جستجوگر ۲ معتبر نیست.');
        }
      }
      if (const [
        'finder.queue',
        'finder.seen',
        'finder.list.0',
        'finder.list.1',
        'finder.list.2'
      ].contains(key)) {
        final list = jsonDecode(value);
        if (list is! List) {
          throw const FormatException('فهرست هوش جستجوگر ۲ معتبر نیست.');
        }
      }
      if (key == 'discoveredSources') {
        final list = jsonDecode(value);
        if (list is! List ||
            list.length > 60 ||
            !list.every((e) =>
                e is Map &&
                e['url'] is String &&
                (e['name'] == null || e['name'] is String) &&
                publicChannel(e['url'], name: e['name']) != null)) {
          throw const FormatException('تنظیم کانال‌های افزوده‌شده معتبر نیست.');
        }
      }
      if (key == 'autoRefresh' && !['true', 'false'].contains(value)) {
        throw const FormatException('تنظیم نوسازی معتبر نیست.');
      }
      record['row'] = {'key': key, 'value': value};
    case 'sync':
      text('endpoint', max: 512);
      date('attempted_at');
      date('success_at', nullable: true);
      text('message', max: 50000);
      record['row'] = {
        for (final k in ['endpoint', 'attempted_at', 'success_at', 'message'])
          k: row[k]
      };
  }
}

// The total backup stream is intentionally uncapped. Bound each raw line before
// decoding, including corrupt files without newlines, to protect device memory.
Stream<String> _boundedLines(File file) async* {
  var builder = BytesBuilder(copy: false);
  await for (final raw in MarketBackup._rawBackupBytes(file)) {
    final chunk = raw is Uint8List ? raw : Uint8List.fromList(raw);
    var start = 0;
    for (var i = 0; i < chunk.length; i++) {
      if (chunk[i] != 10) continue;
      if (builder.length + i - start > 2 * 1024 * 1024) {
        throw const FormatException('رکورد بکاپ بیش از حد بزرگ است.');
      }
      builder.add(Uint8List.sublistView(chunk, start, i));
      yield utf8.decode(builder.takeBytes());
      builder = BytesBuilder(copy: false);
      start = i + 1;
    }
    if (builder.length + chunk.length - start > 2 * 1024 * 1024) {
      throw const FormatException('رکورد بکاپ بیش از حد بزرگ است.');
    }
    if (start < chunk.length) builder.add(Uint8List.sublistView(chunk, start));
  }
  if (builder.isNotEmpty) yield utf8.decode(builder.takeBytes());
}
