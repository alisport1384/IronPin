import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../domain/market.dart';
import '../domain/tax_policy.dart';
import '../domain/maps_resolver.dart';
import '../domain/ocr.dart';
import '../domain/photo_scan.dart';
import '../domain/range_projection.dart';
import '../domain/row_facts.dart';
import '../domain/searcher.dart';
import '../domain/range_worker.dart';
import 'range_session.dart';
import 'background_scan.dart';
import 'external_scanner.dart';
import 'source_finder_io.dart';
import 'sources.dart';
import 'store.dart';
import 'app_logger.dart';

class MarketController extends ChangeNotifier {
  final MarketStore store;
  final SourceClient client;

  /// Reads the pictures a source publishes; no manual pick anywhere.
  final PhotoScanner photoScanner;
  final MarketFilter filter = MarketFilter()
    ..sort = 'latest'
    // A fresh controller already answers with the primary window; `init` only
    // restores what the user saved.
    ..windowDays = defaultWindowDays;
  List<Quote> quotes = [];

  /// How many pictures the scanner read during the last scan, and what it saw.
  /// The user never picks a picture: the scan reads the ones the sources publish.
  int photosScanned = 0;
  String photoReport = '';
  final List<SourceEndpoint> discoveredSources = [];

  /// هوش جستجوگر ۲: builds the three lists of places that sell goods and
  /// hands each completed list to the app (see `domain/source_finder.dart`).
  late final SourceFinder finder = SourceFinder(store, client: client.client);

  /// Sources of those lists that هوش جستجوگر ۱ accepted (at least one valid
  /// row). They are ordinary routes from then on: listed, refreshed, and
  /// switched off by the user like any other.
  List<SourceEndpoint> finderSources = [];
  bool finderEnabled = true;
  bool externalScanMode = false;
  bool skipScannedMode = false;
  int skipScannedHours = 6;
  Map<String, DateTime> scannedAtMap = {};
  Future<void> _scannedPersistTail = Future<void>.value();
  bool taxEnabled = false;
  double taxPercent = 13;
  String externalScannerUrl = defaultExternalScannerUrl;
  int externalTotalSources = 0;
  int refreshTotal = 0;
  int refreshSkipped = 0;
  static const Duration defaultFreshSkipWindow = Duration(minutes: 30);

  Duration get skipScannedWindow => Duration(hours: skipScannedHours);
  FinderReport? finderReport;
  Timer? _finderTimer;
  StreamSubscription<dynamic>? _networkSub;

  static const _networkEvents =
      EventChannel('ir.ironpin.ironpin/network_events');
  static const _networkMethods = MethodChannel('ir.ironpin.ironpin/network');

  List<SourceEndpoint> get availableEndpoints {
    final ids = <String>{};
    final keys = <String>{};
    return [
      for (final e in [...endpoints, ...discoveredSources, ...finderSources])
        if (ids.add(e.id) && keys.add(endpointCanonicalKey(e))) e
    ];
  }

  /// Subscribes to native Android connectivity transitions so every new
  /// internet connection (Wi-Fi, mobile data, or VPN change) immediately wakes
  /// Smart Search 2 and its handoff queue.
  void startNetworkWatch() {
    if (_networkSub != null || disposed) return;
    try {
      _networkSub = _networkEvents.receiveBroadcastStream().listen((event) {
        if (disposed) return;
        if (event is Map && event['type'] == 'connected') {
          unawaited(onInternetConnected());
        }
      }, onError: (_) {
        _networkSub = null;
      });
    } catch (_) {
      _networkSub = null;
    }
  }

  /// Triggered on every internet connection event. Clears network cooldowns,
  /// restarts search if `در نوبت` is empty, and runs discovery/delivery right away.
  Future<void> onInternetConnected() async {
    if (disposed || !finderEnabled || externalScanMode) return;
    try {
      await finder.onNetworkConnected();
      unawaited(
          AppLogger.instance.record('discovery', 'finder_network_connected', {
        'round': finder.state.round + 1,
      }));
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'finder');
    }
    unawaited(BackgroundScanScheduler.armConnectWakeup(enabled: finderEnabled)
        .catchError((Object _) {}));
    startFinder(first: const Duration(milliseconds: 250));
    _notify();
  }

  /// Called when the app returns to the foreground: syncs background progress
  /// and wakes Smart Search 2 immediately if the device has internet.
  Future<void> onAppResumed() async {
    await refreshBackgroundState();
    if (disposed || !finderEnabled || externalScanMode) return;
    var connected = false;
    try {
      final status =
          await _networkMethods.invokeMethod<Map<Object?, Object?>>('status');
      connected = status?['connected'] == true;
    } catch (_) {
      connected = finder.state.lastError.contains('اینترنت');
    }
    if (connected) {
      await finder.onNetworkConnected();
    }
    startFinder(first: const Duration(milliseconds: 350));
  }

  /// Switches on what هوش جستجوگر ۱ accepted since the last look — in this
  /// run or in a background one — while preventing duplicates with existing
  /// built-in or discovered sources.
  Future<void> applyFinderAccepted() async {
    final existingKeys = {
      for (final e in [...endpoints, ...discoveredSources])
        endpointCanonicalKey(e)
    };
    final existingIds = {
      for (final e in [...endpoints, ...discoveredSources]) e.id
    };
    finderSources = [
      for (final e in finder.acceptedEndpoints())
        if (!existingIds.contains(e.id) &&
            !existingKeys.contains(endpointCanonicalKey(e)))
          e
    ];
    final ids = [
      for (final id in await finder.takeUnapplied())
        if (finderSources.any((e) => e.id == id)) id
    ];
    if (ids.isEmpty) return;
    enabled.addAll(ids);
    await store.setSetting('enabled', jsonEncode(enabled.toList()));
    unawaited(AppLogger.instance
        .record('discovery', 'finder_sources_enabled', {'added': ids.length}));
  }

  Future<void> setFinderEnabled(bool value) async {
    finderEnabled = value;
    await store.setSetting('finder.enabled', '$value');
    try {
      await BackgroundScanScheduler.configureFinder(
          enabled: value && !externalScanMode);
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'finder');
    }
    if (value && !externalScanMode) {
      startNetworkWatch();
      startFinder(first: const Duration(milliseconds: 300));
    } else {
      _finderTimer?.cancel();
      _finderTimer = null;
    }
    _notify();
  }

  /// Registers the background task that continues the lists whenever the
  /// phone is online, also while the app is closed.
  Future<void> scheduleFinder() async {
    try {
      await BackgroundScanScheduler.configureFinder(
          enabled: finderEnabled && !externalScanMode);
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'finder');
    }
  }

  /// Keeps the list builder working while the app is open. Every tick delivers
  /// waiting `در نوبت` items first, triggers a new round immediately whenever
  /// `در نوبت` reaches zero, runs a brisk discovery slice, and delivers again.
  void startFinder({Duration first = const Duration(seconds: 1)}) {
    startNetworkWatch();
    _finderTimer?.cancel();
    _finderTimer = null;
    if (!finderEnabled || externalScanMode || disposed) return;
    _finderTimer = Timer(first, () => unawaited(_finderTick()));
  }

  Future<void> _finderTick() async {
    _finderTimer = null;
    if (disposed || !finderEnabled || externalScanMode) return;
    var wait = const Duration(seconds: 20);
    if (!busy && !transferring && foreground) {
      var deliveredBefore = 0;
      if (finder.handoffBatch(limit: 1).isNotEmpty) {
        final d = await deliverFinderNow(limit: 6);
        if (d > 0) deliveredBefore = d;
      }
      if (finder.handoffBatch(limit: 1).isEmpty) {
        await finder.ensureSearchingWhenQueueEmpty(
            drainedJustNow: deliveredBefore > 0);
      }
      final report = await runFinderNow(maxSteps: 10);
      if (report != null && !report.offline) {
        final given = await deliverFinderNow(limit: 6);
        if (finder.handoffBatch(limit: 1).isEmpty) {
          await finder.ensureSearchingWhenQueueEmpty(
              drainedJustNow: given > 0 || deliveredBefore > 0);
        }
      }
      if (finder.handoffBatch(limit: 1).isNotEmpty) {
        wait = const Duration(seconds: 2);
      } else if (report != null) {
        wait = report.offline
            ? const Duration(seconds: 45)
            : report.idle
                ? const Duration(seconds: 30)
                : const Duration(seconds: 4);
      }
    }
    if (!disposed && finderEnabled && !externalScanMode) {
      _finderTimer = Timer(wait, () => unawaited(_finderTick()));
    }
  }

  /// One slice of the list builder, now. Never runs on top of a refresh.
  Future<FinderReport?> runFinderNow({int maxSteps = 10}) async {
    if (disposed ||
        externalScanMode ||
        busy ||
        transferring ||
        finder.running) {
      return null;
    }
    try {
      final report = await finder.runSlice(
          maxSteps: maxSteps,
          budget: const Duration(seconds: 28),
          cancelled: () =>
              disposed || busy || transferring || externalScanMode);
      finderReport = report;
      if (report.steps > 0) {
        unawaited(AppLogger.instance.record('discovery', 'finder_slice', {
          'steps': report.steps,
          'offline': report.offline,
          'found': finder.state.entries.length
        }));
      }
      return report;
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'finder');
      return null;
    } finally {
      _notify();
    }
  }

  Future<void>? _delivery;
  bool _stopDelivery = false;

  /// Gives waiting entries to هوش جستجوگر ۱ now without holding the SQLite
  /// refresh lock during HTTP/OCR I/O. If `در نوبت` reaches zero afterwards,
  /// automatically queues the next search round.
  Future<int> deliverFinderNow({int limit = 6}) async {
    if (externalScanMode) return 0;
    if (disposed ||
        busy ||
        transferring ||
        !finderEnabled ||
        _delivery != null ||
        finder.running) {
      return -1;
    }
    final done = Completer<void>();
    _delivery = done.future;
    _stopDelivery = false;
    var accepted = -1;
    try {
      await finder.sync();
      if (finder.handoffBatch(limit: 1).isEmpty) return 0;
      accepted = await deliverFinderBatch(store, client, finder,
          windowDays: discoveryDays,
          limit: limit,
          photos: photoScanner,
          alreadyLocked: false,
          cancelled: () =>
              disposed || _stopDelivery || transferring || externalScanMode);
      if (accepted > 0) {
        await applyFinderAccepted();
        rangeSession.invalidate();
        historyRevision++;
        await reload();
        unawaited(AppLogger.instance
            .record('discovery', 'finder_accepted', {'sources': accepted}));
      }
      if (finder.handoffBatch(limit: 1).isEmpty) {
        await finder.ensureSearchingWhenQueueEmpty(
            drainedJustNow: accepted > 0);
      }
      return accepted;
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'finder');
      return accepted;
    } finally {
      _delivery = null;
      done.complete();
      _notify();
    }
  }

  /// Starting points for the list builder: the research lists shipped with
  /// the app and the home pages of the sellers the app already reads.
  Future<void> _seedFinder() async {
    if (finder.state.seeded) return;
    final candidates = <String>[
      for (final key in const [
        'telegram_channels',
        'other_channels',
        'sources'
      ])
        for (final row in (registry[key] as List? ?? const []))
          if (row is Map && row['url'] is String) row['url'] as String
    ];
    final pages = <String>{
      for (final e in endpoints)
        if (!const {'telegram', 'eitaa', 'bale', 'rubika'}.contains(e.parser))
          Uri(scheme: 'https', host: Uri.parse(e.url).host, path: '/')
              .toString()
    };
    await finder.seed(candidates: candidates, pages: pages);
  }

  Future<void> rememberSources(Iterable<SourceEndpoint> found) async {
    final ids = {for (final e in availableEndpoints) e.id};
    final keys = {for (final e in availableEndpoints) endpointCanonicalKey(e)};
    var changed = false;
    for (final e in found) {
      final cKey = endpointCanonicalKey(e);
      if (ids.contains(e.id) ||
          keys.contains(cKey) ||
          discoveredSources.length >= 60) {
        continue;
      }
      ids.add(e.id);
      keys.add(cKey);
      discoveredSources.add(e);
      changed = true;
    }
    if (changed) {
      await finder.registerKnownEndpoints(discoveredSources);
      await store.setSetting(
          'discoveredSources',
          jsonEncode(discoveredSources
              .map((e) => {'url': e.url, 'name': e.name})
              .toList()));
      await AppLogger.instance.record('discovery', 'public_links_found',
          {'total': discoveredSources.length});
    }
  }

  Future<void> addPublicSource(String raw) async {
    final candidate = publicChannel(raw);
    if (candidate == null) {
      throw const FormatException(
          'پیوند عمومی کانال ایتا/بله/روبیکا/تلگرام معتبر نیست؛ دعوت، تلفن و ربات پذیرفته نمی‌شود.');
    }
    final targetKey = endpointCanonicalKey(candidate);
    final existing = availableEndpoints
        .where(
            (e) => e.id == candidate.id || endpointCanonicalKey(e) == targetKey)
        .firstOrNull;
    if (existing == null) {
      await rememberSources([candidate]);
      if (!discoveredSources.any((e) =>
          e.id == candidate.id || endpointCanonicalKey(e) == targetKey)) {
        throw const FormatException('ظرفیت فهرست کشف منابع پر است.');
      }
    }
    await setEnabled(existing?.id ?? candidate.id, true);
  }

  Map<String, Map<String, Object?>> states = {};
  Map<String, dynamic> registry = {};
  List<String> cities = [];
  // Every registered route is enabled from the first run. Only a route the user
  // turns off later stays off (and a channel discovered from a public post is
  // still opt-in, because it is a candidate, not a registered source).
  Set<String> enabled = {for (final e in endpoints) e.id};
  bool busy = false, ready = false, autoRefresh = false, disposed = false;

  /// Why the last refresh attempt did nothing (empty when it ran or was not
  /// attempted). The button shows it, so a blocked refresh is never silent.
  String refreshBlockedReason = '';

  /// When the archive last finished a refresh, read from the archive itself so
  /// it survives restarts and is the same in the foreground and background.
  DateTime? lastRefreshAt;

  Timer? _refreshHeartbeat;
  bool foreground = true;
  int scanIntervalMinutes = 30;
  String? lastBackgroundScan;

  /// Last foreground scan of the continuous watch (see [startForegroundWatch]).
  DateTime? lastWatchScan;
  Timer? _watchTimer;
  int lastBackgroundScanCount = 0;
  int finished = 0, historyRevision = 0;
  String get selectedCity => filter.city;

  /// The primary window of the whole app: what a refresh registers and what
  /// every tab shows by default. One month, as chosen by the user.
  int discoveryDays = defaultWindowDays;

  /// A tab may narrow the primary window, or widen it; `-1` means "inherit".
  /// The calculation tab has no time filter at all.
  int pricesDays = -1, rangeDays = -1, chartDays = -1;

  static const defaultWindowDays = 30;
  int get pricesWindow => pricesDays >= 0 ? pricesDays : discoveryDays;
  int get rangeWindow => rangeDays >= 0 ? rangeDays : discoveryDays;
  int get chartWindow => chartDays >= 0 ? chartDays : discoveryDays;

  bool loggingEnabled = false;
  Future<void> setCity(String city) async {
    // A different city is a different query; derived answers never cross it.
    rangeSession.invalidate();
    filter.city = city.trim();
    filter.cityKind = 'all';
    _filtered = [];
    _filteredCity = selectedCity;
    _filterKey = '';
    candidates = null;
    _candidateKey = '';
    await store.setSetting('selectedCity', selectedCity);
    _notify();
    unawaited(prepareCandidates());
  }

  Future<void> setLogging(bool value) async {
    loggingEnabled = value;
    await AppLogger.instance.setEnabled(value);
    await store.setSetting('loggingEnabled', '$value');
    _notify();
  }

  /// Sets the primary capture window and re-derives everything that depended
  /// on the previous one.
  Future<void> setDiscoveryDays(int days) async {
    if (days == discoveryDays) return;
    discoveryDays = days;
    await store.setSetting('windowDays', '$days');
    await _windowChanged();
  }

  /// Sets one tab's own time filter; `-1` restores "same as the primary window".
  Future<void> setTabDays(String tab, int days) async {
    switch (tab) {
      case 'prices':
        if (pricesDays == days) return;
        pricesDays = days;
      case 'range':
        if (rangeDays == days) return;
        rangeDays = days;
      case 'chart':
        if (chartDays == days) return;
        chartDays = days;
      default:
        return;
    }
    await store.setSetting('windowDays:$tab', '$days');
    await _windowChanged();
  }

  Future<void> _windowChanged() async {
    filter.windowDays = pricesWindow;
    // Every derived answer of the old window is void.
    rangeSession.invalidate();
    _filtered = [];
    _filterKey = '';
    _filteredCity = '';
    _chartOptionsCache = null;
    _chartOptionsKey = '';
    _preparingChartKey = '';
    _chartOptionsGen++;
    candidates = null;
    _candidateKey = '';
    _rowCache = null;
    _rowCacheKey = '';
    _notify();
    if (ready) {
      unawaited(prepareCandidates());
    }
  }

  void historyChanged() {
    historyRevision++;
    historyEpoch++;
    // The archive changed: nothing derived from the old one may be served.
    rangeSession.invalidate();
    candidates = null;
    _candidateKey = '';
    _notify();
    unawaited(prepareCandidates());
  }

  String? startupError;
  bool transferring = false;
  final Map<String, int> endpointRevisions = {};
  int historyEpoch = 0;
  MarketController(this.store,
      {SourceClient? client, PhotoScanner? photoScanner})
      : client = client ?? SourceClient(),
        photoScanner = photoScanner ??
            PhotoScanner(
                client: (client ?? SourceClient()).client,
                engine: OcrEngine.platform());

  /// In-memory index of the archive and its confirmed answers. Purely additive:
  /// every answer is derived from the stored payloads, and any write drops it.
  late final RangeSession rangeSession = RangeSession(store);

  /// Hands the derived index to the standing range worker as soon as the
  /// archive is loaded. This is now explicit opt-in only: automatically warming
  /// it alongside prices duplicates the full index at the refresh memory peak.
  Future<void> warmRangeIndex() async {
    if (disposed || busy) return;
    try {
      final at = DateTime.now().toUtc();
      final session = rangeSession;
      await session.ensureIndex(at, windowDays: rangeWindow);
      if (disposed || busy) return;
      // The worker holds rows, so a token it no longer matches must start from a
      // clean worker: a stale token would answer with another archive's rows.
      final worker = RangeWorker.shared;
      if (worker.isLoaded && !worker.holdsToken(session.dataToken)) {
        worker.dispose();
      }
      await worker.load(session.dataToken, session.indexRowsSnapshot);
    } catch (e, stack) {
      AppLogger.instance.capture(e, stack, section: 'range_worker');
    }
  }

  Future<void> init() async {
    await AppLogger.instance.checkpoint('startup');
    final cfg = await store.settingsMap(const [
      'selectedCity',
      'windowDays',
      'windowDays:prices',
      'windowDays:range',
      'windowDays:chart',
      'loggingEnabled',
      'discoveredSources',
      'finder.enabled',
      'scan.mode',
      'scan.skipMode',
      'scan.skipHours',
      'scan.scannedAtMap',
      'external.scanner.url',
      'enabled',
      'sourcesVersion',
      'analysisSourcesVersion',
      'sheetSourcesVersion',
      'allRegisteredSourcesEnabledVersion',
      'mashhadSourcesVersion',
      'autoRefresh',
      'scanIntervalMinutes',
      'tax.enabled',
      'tax.percent',
      'lastRefresh',
      'lastBackgroundScan',
      'lastBackgroundScanCount',
    ]);
    filter.city = cfg['selectedCity'] ?? '';
    filter.cityKind = 'all';
    discoveryDays = int.tryParse(cfg['windowDays'] ?? '') ?? defaultWindowDays;
    if (discoveryDays < 0) discoveryDays = defaultWindowDays;
    pricesDays = int.tryParse(cfg['windowDays:prices'] ?? '') ?? -1;
    rangeDays = int.tryParse(cfg['windowDays:range'] ?? '') ?? -1;
    chartDays = int.tryParse(cfg['windowDays:chart'] ?? '') ?? -1;
    filter.windowDays = pricesWindow;
    loggingEnabled = cfg['loggingEnabled'] == 'true';
    await AppLogger.instance.setEnabled(loggingEnabled);
    registry = jsonDecode(await rootBundle.loadString('assets/registry.json'));
    final cityData =
        jsonDecode(await rootBundle.loadString('assets/cities.json')) as List;
    cities = cityData.map((x) => x['name'] as String).toSet().toList()..sort();
    cities.remove('مشهد');
    cities.insert(0, 'مشهد');
    client.cityNames = cities;
    filter.queryCities = cities;
    final savedLinks = cfg['discoveredSources'];
    if (savedLinks != null) {
      try {
        await rememberSources((jsonDecode(savedLinks) as List)
            .map((x) =>
                publicChannel(x['url'] as String, name: x['name'] as String?))
            .whereType<SourceEndpoint>());
      } catch (error, stack) {
        AppLogger.instance.capture(error, stack, section: 'discovery');
      }
    }
    final finderEnabledRaw = cfg['finder.enabled'];
    finderEnabled = finderEnabledRaw != 'false';
    externalScanMode = cfg['scan.mode'] == 'external';
    skipScannedMode = cfg['scan.skipMode'] == 'true';
    final savedSkipHours = int.tryParse(cfg['scan.skipHours'] ?? '') ?? 6;
    skipScannedHours = savedSkipHours.clamp(1, 168);
    scannedAtMap = decodeScannedAtMap(cfg['scan.scannedAtMap']);
    final savedExtUrl = cfg['external.scanner.url']?.trim() ?? '';
    externalScannerUrl =
        ExternalScanner.resolveExternalScannerUrl(savedExtUrl);
    if (savedExtUrl.isNotEmpty && externalScannerUrl != savedExtUrl) {
      await store.setSetting(
          'external.scanner.url', externalScannerUrl);
    }
    taxEnabled = cfg['tax.enabled'] == 'true';
    taxPercent = double.tryParse(cfg['tax.percent'] ?? '') ?? 13;
    if (taxPercent < 0 || taxPercent > 100) taxPercent = 13;
    TaxPolicy.enabled = taxEnabled;
    TaxPolicy.percent = taxPercent;
    if (finderEnabledRaw == null) {
      await store.setSetting('finder.enabled', '$finderEnabled');
    }
    try {
      await finder.registerKnownEndpoints(discoveredSources);
      await finder.load(force: true);
      finderSources = [
        for (final e in finder.acceptedEndpoints())
          if (!endpoints.any(
                  (b) => endpointCanonicalKey(b) == endpointCanonicalKey(e)) &&
              !discoveredSources.any(
                  (d) => endpointCanonicalKey(d) == endpointCanonicalKey(e)))
            e
      ];
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'finder');
    }
    final setting = cfg['enabled'];
    if (setting != null) {
      enabled = (jsonDecode(setting) as List)
          .cast<String>()
          .where((id) => availableEndpoints.any((e) => e.id == id))
          .toSet();
    }
    try {
      await applyFinderAccepted();
      await _seedFinder();
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'finder');
    }
    final upgradeWrites = <String, String>{};
    if (cfg['sourcesVersion'] != '2') {
      enabled.addAll(
          ['telegram-mashhad', 'telegram-ahanresan', 'telegram-ahanemashhad']);
      upgradeWrites['sourcesVersion'] = '2';
    }
    if (cfg['analysisSourcesVersion'] != '1') {
      enabled
          .addAll(['public-eitaa-modiranahan', 'public-bale-novinparsgroup']);
      upgradeWrites['analysisSourcesVersion'] = '1';
    }
    if (cfg['sheetSourcesVersion'] != '1') {
      enabled.addAll(['fardad-sheet', 'mashhad-sheet']);
      upgradeWrites['sheetSourcesVersion'] = '1';
    }
    // Explicit user request: all curated sources ON, once on upgrade.
    // Unreviewed discovered links are candidates, not confirmed source adapters.
    if (cfg['allRegisteredSourcesEnabledVersion'] != '4') {
      enabled.addAll(endpoints.map((e) => e.id));
      upgradeWrites['allRegisteredSourcesEnabledVersion'] = '4';
    }
    // Add only the eight newly requested routes once; preserve old OFF choices.
    if (cfg['mashhadSourcesVersion'] != '072') {
      enabled.addAll(mashhadV072EndpointIds);
      upgradeWrites['mashhadSourcesVersion'] = '072';
    }
    if (upgradeWrites.isNotEmpty) {
      upgradeWrites['enabled'] = jsonEncode(enabled.toList());
      await store.setSettings(upgradeWrites);
    }
    autoRefresh = cfg['autoRefresh'] == 'true';
    scanIntervalMinutes = int.tryParse(cfg['scanIntervalMinutes'] ?? '') ?? 30;
    if (![15, 30, 60].contains(scanIntervalMinutes)) scanIntervalMinutes = 30;
    lastRefreshAt = DateTime.tryParse(cfg['lastRefresh'] ?? '')?.toLocal();
    lastBackgroundScan = cfg['lastBackgroundScan'];
    lastBackgroundScanCount =
        int.tryParse(cfg['lastBackgroundScanCount'] ?? '') ?? 0;
    try {
      await BackgroundScanScheduler.configure(
          enabled: autoRefresh, intervalMinutes: scanIntervalMinutes);
    } catch (error, stack) {
      autoRefresh = false;
      await store.setSetting('autoRefresh', 'false');
      AppLogger.instance.capture(error, stack, section: 'background_scan');
    }
    await reload();
    ready = true;
    await AppLogger.instance
        .checkpoint('startup_prices_ready', rows: quotes.length);
    unawaited(prepareCandidates());
    unawaited(AppLogger.instance.record('lifecycle', 'market_ready',
        {'cachedRows': quotes.length, 'enabled': enabled.length}));
    startForegroundWatch();
    if (!externalScanMode && finderEnabled) startFinder();
    _notify();
  }

  void _notify() {
    if (!disposed) notifyListeners();
  }

  void changed() {
    unawaited(AppLogger.instance.record('filter', 'changed', {
      'category': filter.category,
      'city': filter.city,
      'size': filter.size,
      'thickness': filter.thickness,
      'queryLength': filter.query.length
    }));
    // A changed scope is a changed candidate list; a changed sort or a price
    // bound is only a re-sort and needs no new selection.
    if (_candidateKey != _currentCandidateKey && !disposed) {
      unawaited(prepareCandidates());
    }
    _notify();
  }

  int _quotesMetaIdentity = 0;
  Map<String, Quote> _quotesById = const {};
  List<String> _availableCategories = const [];
  List<String> _availableMaterials = const [];

  void _ensureQuotesMeta() {
    final id = identityHashCode(quotes);
    if (id == _quotesMetaIdentity && _quotesById.length == quotes.length) {
      return;
    }
    _quotesMetaIdentity = id;
    final byId = <String, Quote>{};
    final cats = <String>{};
    final mats = <String>{};
    for (final q in quotes) {
      byId[q.id] = q;
      if (q.category.isNotEmpty) cats.add(q.category);
      if (q.material.isNotEmpty) mats.add(q.material);
    }
    _quotesById = byId;
    _availableCategories = cats.toList()..sort();
    _availableMaterials = mats.toList()..sort();
  }

  /// O(1) lookup by offer ID, avoiding linear scans of 50,000+ quotes on UI builds.
  Quote? quoteById(String id) {
    _ensureQuotesMeta();
    return _quotesById[id];
  }

  List<String> get availableCategories {
    _ensureQuotesMeta();
    return _availableCategories;
  }

  List<String> get availableMaterials {
    _ensureQuotesMeta();
    return _availableMaterials;
  }

  List<Quote>? _chartOptionsCache;
  String _chartOptionsKey = '';
  String _preparingChartKey = '';
  int _chartOptionsGen = 0;

  bool get chartOptionsLoading =>
      _chartOptionsCache == null &&
      _preparingChartKey.isNotEmpty &&
      quotes.length > 10000;

  String _currentChartOptionsKey(DateTime now) =>
      '${identityHashCode(quotes)}\u0001${quotes.length}'
      '\u0001${filter.basis}\u0001$chartWindow'
      '\u0001$_filterKey\u0001${now.millisecondsSinceEpoch ~/ 60000}';

  List<Quote> _buildChartOptionsSync(DateTime now) {
    final basis = filter.basis;
    final seen = <String>{};
    final options = <Quote>[];
    void add(Iterable<Quote> source) {
      for (final q in source) {
        if (!insideWindow(q, now, chartWindow)) continue;
        if (q.tomanFor(basis) == null) continue;
        if (seen.add(q.id)) options.add(q);
      }
    }

    if (quotes.length <= 200 || _filterKey == _currentFilterKey) {
      add(filtered);
    }
    add(quotes);
    return options;
  }

  /// Every stored offer that has a real price in the chart basis, deduplicated
  /// by id, with the current feed rows first. On small/medium archives
  /// (`<= 10000`) this builds synchronously; on massive archives it kicks off
  /// a sliced non-blocking build and returns the most recent cached list until
  /// ready so the Chart tab never freezes the UI thread.
  List<Quote> get chartOptions {
    final now = DateTime.now().toUtc();
    final key = _currentChartOptionsKey(now);
    final cached = _chartOptionsCache;
    if (cached != null && key == _chartOptionsKey) return cached;
    if (quotes.length <= 10000) {
      final options = _buildChartOptionsSync(now);
      _chartOptionsCache = options;
      _chartOptionsKey = key;
      _preparingChartKey = '';
      return options;
    }
    if (_preparingChartKey != key && !disposed) {
      _preparingChartKey = key;
      unawaited(_prepareChartOptions(key, now));
    }
    return cached ?? const <Quote>[];
  }

  Future<void> _prepareChartOptions(String key, DateTime now) async {
    final gen = ++_chartOptionsGen;
    final basis = filter.basis;
    final window = chartWindow;
    final snapshot = quotes;
    final seen = <String>{};
    final options = <Quote>[];

    Future<bool> scanList(List<Quote> list) async {
      var i = 0;
      while (i < list.length) {
        if (disposed ||
            gen != _chartOptionsGen ||
            !identical(snapshot, quotes)) {
          return false;
        }
        final sw = Stopwatch()..start();
        final sliceEnd = (i + 2500).clamp(0, list.length);
        while (i < sliceEnd) {
          final chunkEnd = (i + 64).clamp(0, sliceEnd);
          for (; i < chunkEnd; i++) {
            final q = list[i];
            if (!insideWindow(q, now, window)) continue;
            if (q.tomanFor(basis) == null) continue;
            if (seen.add(q.id)) options.add(q);
          }
          if (sw.elapsedMilliseconds >= 5) break;
        }
        if (i < list.length) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      return true;
    }

    if (_filterKey == _currentFilterKey && _filtered.isNotEmpty) {
      if (!await scanList(_filtered)) return;
    }
    if (!await scanList(snapshot)) return;
    if (disposed || gen != _chartOptionsGen) return;
    _chartOptionsCache = options;
    _chartOptionsKey = key;
    _preparingChartKey = '';
    _notify();
  }

  /// Candidate rows of the prices tab, prepared from the stored archive as soon
  /// as it is loaded, so nothing has to be "prepared" when the tab is opened.
  CandidateSet? candidates;
  String _candidateKey = '';
  String _preparingCandidateKey = '';
  Future<void>? _preparingFuture;

  List<Quote>? _rowCache;
  String _rowCacheKey = '';
  int _candidateRunSeq = 0;

  /// True while the prepared list has rows that were not built yet.
  bool get moreCandidates => (candidates?.total ?? 0) > candidateRows.length;

  bool get preparingCandidates => _preparingCandidateKey.isNotEmpty;

  /// Builds one more page and tells the tab to draw it.
  void showMoreCandidates() {
    final c = candidates;
    if (c == null || !moreCandidates) return;
    c.extend();
    _rowCacheKey = '';
    _notify();
  }

  List<Quote> get candidateRows {
    final c = candidates;
    // While a changed scope is being prepared, keep showing the previous set;
    // when no candidate set exists yet on a loaded large archive (>2000), wait
    // for `prepareCandidates()` instead of cloning 16k+ Quote objects into
    // `filtered`. (In-memory tests that assign `quotes` directly without
    // `init`/`reload` keep `_quotesLoaded == false`.)
    if (c == null) {
      if (quotes.length > 2000 && _quotesLoaded) {
        return const <Quote>[];
      }
      return filtered;
    }
    final f = filter;
    final key = '$_candidateKey\u0001${c.total}\u0001${c.quotes.length}'
        '\u0001${f.sort}\u0001${f.mashhadFirst}';
    final cached = _rowCache;
    if (cached != null && key == _rowCacheKey) return cached;

    List<Quote> rows;
    if (f.sort == 'latest' && !f.mashhadFirst) {
      // `CandidateSet` is already ordered newest-first (`market_at DESC, id ASC`)
      // and already filtered by `selectCandidates` (including price bounds and
      // freshness). Returning the built page directly is O(1).
      rows = List<Quote>.unmodifiable(c.quotes);
    } else if (c.wires.isNotEmpty && f.sort == 'latest') {
      // Wires arrive newest-first from the index. The only remaining order
      // rule is "Mashhad first within the same announcement moment", which
      // is a linear pass over equal-date groups -- never a full sort inside
      // `build`, where the old code re-sorted the whole scope (O(n log n)
      // map lookups and string allocations per comparison) on every new
      // candidate set.
      final ordered = _latestOrder(c.wires, mashhadFirst: f.mashhadFirst);
      rows = LazyQuoteList(ordered.length > c.quotes.length
          ? ordered.sublist(0, c.quotes.length)
          : ordered);
    } else if (c.wires.isNotEmpty) {
      // Sort raw index maps directly without materialising off-screen `Quote`
      // objects; wrap in `LazyQuoteList` so `rows.length` is exact and only
      // visible rows on screen construct `Quote` instances.
      rows = LazyQuoteList(_sortCandidateWires(c.wires));
    } else {
      if (f.sort != 'latest') c.extend(c.total);
      rows = _sortCandidates(c.quotes, DateTime.now());
    }
    _rowCache = rows;
    _rowCacheKey = key;
    return rows;
  }

  /// Newest-first order with Mashhad first inside each equal-date group.
  ///
  /// The input is already ordered `market_at DESC, id ASC` (the index keeps
  /// it that way and selection preserves it), so this is one linear scan:
  /// inside a run of equal `market_at`, Mashhad rows keep their relative
  /// order and move ahead of the others, exactly as the old comparator
  /// decided. No comparisons, no allocations per row pair.
  List<Map<String, Object?>> _latestOrder(List<Map<String, Object?>> wires,
      {required bool mashhadFirst}) {
    if (!mashhadFirst || wires.length <= 1) return wires;
    final out = <Map<String, Object?>>[];
    var i = 0;
    while (i < wires.length) {
      final at = (wires[i]['market_at'] as int?) ?? 0;
      var j = i + 1;
      while (
          j < wires.length && (((wires[j]['market_at'] as int?) ?? 0) == at)) {
        j++;
      }
      // One group [i, j): Mashhad first, both halves in their given order.
      for (var k = i; k < j; k++) {
        if (wires[k]['seller_city'] == 'مشهد') out.add(wires[k]);
      }
      for (var k = i; k < j; k++) {
        if (wires[k]['seller_city'] != 'مشهد') out.add(wires[k]);
      }
      i = j;
    }
    return out;
  }

  /// The number of offers the scope really has, ready ones or not.
  int get candidateCount =>
      candidates?.total ??
      ((quotes.length > 2000 && _quotesLoaded) ? 0 : filtered.length);

  String get _currentCandidateKey => [
        filter.basis,
        filter.query,
        filter.city,
        filter.cityKind,
        filter.category,
        filter.material,
        filter.size,
        filter.thickness,
        filter.grade,
        filter.unit,
        filter.recentWeek,
        filter.includeUnpriced,
        filter.onlyFresh,
        filter.minPrice,
        filter.maxPrice,
        filter.windowDays,
        quotes.length,
        identityHashCode(quotes),
        historyRevision,
      ].join('\u0001');

  List<Map<String, Object?>> _sortCandidateWires(
      List<Map<String, Object?>> wires) {
    final f = filter;
    final n = wires.length;
    if (n <= 1) return wires;
    final order = List<int>.generate(n, (i) => i);
    if (f.sort == 'latest') {
      order.sort((ia, ib) {
        final a = wires[ia], b = wires[ib];
        final byDate = ((b['market_at'] as int?) ?? 0)
            .compareTo((a['market_at'] as int?) ?? 0);
        if (byDate != 0) return byDate;
        if (f.mashhadFirst) {
          final city = (a['seller_city'] == 'مشهد' ? 0 : 1)
              .compareTo(b['seller_city'] == 'مشهد' ? 0 : 1);
          if (city != 0) return city;
        }
        return '${a['id']}'.compareTo('${b['id']}');
      });
      return [for (final i in order) wires[i]];
    }
    final basis = f.basis;
    final desc = f.sort == 'desc';
    final mashhadFirst = f.mashhadFirst;
    final groups = List<String>.generate(
        n, (i) => storedRowComparisonGroup(wires[i], basis));
    final prices =
        List<double?>.generate(n, (i) => storedRowTomanFor(wires[i], basis));
    // Bucket by comparison group first (one hash per row), sort only the
    // distinct group keys, then sort inside each bucket with the cheap
    // precomputed prices. The old single sort compared the long group
    // strings O(n log n) times over the whole scope; this compares them
    // only between distinct groups and keeps the exact same final order.
    final buckets = <String, List<int>>{};
    for (var i = 0; i < n; i++) {
      (buckets[groups[i]] ??= []).add(i);
    }
    final groupKeys = buckets.keys.toList()..sort();
    final out = <Map<String, Object?>>[];
    for (final key in groupKeys) {
      final idx = buckets[key]!;
      idx.sort((ia, ib) {
        final a = wires[ia], b = wires[ib];
        if (mashhadFirst) {
          final p = (a['seller_city'] == 'مشهد' ? 0 : 1)
              .compareTo(b['seller_city'] == 'مشهد' ? 0 : 1);
          if (p != 0) return p;
        }
        final pa = prices[ia], pb = prices[ib];
        if (pa == null && pb == null) {
          return (a['title'] as String? ?? '')
              .compareTo(b['title'] as String? ?? '');
        }
        if (pa == null) return 1;
        if (pb == null) return -1;
        final cmp = pa.compareTo(pb);
        final dir = desc ? -cmp : cmp;
        return dir != 0 ? dir : '${a['id']}'.compareTo('${b['id']}');
      });
      for (final i in idx) {
        out.add(wires[i]);
      }
    }
    return out;
  }

  List<Quote> _sortCandidates(List<Quote> rows, DateTime now) {
    final list = rows.toList();
    final f = filter;
    if (f.sort == 'latest') {
      list.sort((a, b) {
        final byDate = (b.marketAt?.millisecondsSinceEpoch ?? 0)
            .compareTo(a.marketAt?.millisecondsSinceEpoch ?? 0);
        if (byDate != 0) return byDate;
        if (f.mashhadFirst) {
          final city = (a.sellerCity == 'مشهد' ? 0 : 1)
              .compareTo(b.sellerCity == 'مشهد' ? 0 : 1);
          if (city != 0) return city;
        }
        return a.id.compareTo(b.id);
      });
      return list;
    }
    final keys = [for (final q in list) q.comparisonGroup(f.basis)];
    final index = <Quote, int>{
      for (var i = 0; i < list.length; i++) list[i]: i
    };
    list.sort((a, b) {
      final group = keys[index[a]!].compareTo(keys[index[b]!]);
      if (group != 0) return group;
      if (f.mashhadFirst) {
        final p = (a.sellerCity == 'مشهد' ? 0 : 1)
            .compareTo(b.sellerCity == 'مشهد' ? 0 : 1);
        if (p != 0) return p;
      }
      final pa = a.tomanFor(f.basis), pb = b.tomanFor(f.basis);
      if (pa == null && pb == null) return a.title.compareTo(b.title);
      if (pa == null) return 1;
      if (pb == null) return -1;
      final c = pa.compareTo(pb);
      return (f.sort == 'desc' ? -c : c) != 0
          ? (f.sort == 'desc' ? -c : c)
          : a.id.compareTo(b.id);
    });
    return list;
  }

  /// The current scope, expressed so the stored index can decide it.
  CandidateScope candidateScope() => CandidateScope(
        basis: filter.basis,
        query: filter.query,
        // The tab's own window is the selection window; the "only this week"
        // switch narrows it further when it is turned on.
        maxAgeDays: filter.recentWeek && pricesWindow > 7
            ? 7
            : (pricesWindow <= 0 ? 36500 : pricesWindow),
        category: filter.category,
        material: filter.material,
        city: filter.city,
        unit: filter.unit,
        size: filter.size,
        thickness: filter.thickness,
        grade: filter.grade,
        cityKind: filter.cityKind,
        onlyFresh: filter.onlyFresh,
        includeUnpriced: filter.includeUnpriced,
        minPrice: filter.minPrice,
        maxPrice: filter.maxPrice,
        queryCities: filter.queryCities,
      );

  /// Prepares the candidate set from the index. Called after the archive is
  /// loaded and whenever the basis/search/city changes — never from `build`.
  Future<void> prepareCandidates() async {
    if (disposed) return;
    // During a refresh the archive is being rewritten source by source, so an
    // index built now would describe a half-written archive — and holding it
    // means two full representations of the archive in memory at once (the
    // decoded rows *and* the wide index rows) for the whole refresh, which is
    // a possible source of peak memory pressure. The classic
    // filter over the rows already in memory answers meanwhile; the index is
    // built once, when the refresh finishes.
    if (busy) {
      candidates = null;
      _candidateKey = '';
      return;
    }
    final key = _currentCandidateKey;
    if (key == _candidateKey && candidates != null) return;
    if (_preparingCandidateKey == key && _preparingFuture != null) {
      return _preparingFuture!;
    }
    _preparingCandidateKey = key;
    final runSeq = ++_candidateRunSeq;
    final run = () async {
      try {
        final scope = candidateScope();
        await AppLogger.instance
            .checkpoint('candidate_index_start', rows: quotes.length);
        if (disposed || busy || key != _currentCandidateKey) return;
        final set = await rangeSession.candidates(
            scope: scope,
            at: DateTime.now(),
            windowDays: pricesWindow,
            // A newer keystroke supersedes this scan: stop slicing instead
            // of spending the archive pass on an answer nobody will show.
            cancelled: () => runSeq != _candidateRunSeq || disposed);
        if (disposed || busy) return;
        if (key != _currentCandidateKey) return;
        final f = filter;
        if (f.sort != 'latest' && set.wires.isNotEmpty) {
          final sortedWires = await _sortCandidateWiresAsync(
            set.wires,
            basis: f.basis,
            sort: f.sort,
            mashhadFirst: f.mashhadFirst,
            cancelled: () => runSeq != _candidateRunSeq || disposed || busy,
          );
          if (sortedWires == null ||
              disposed ||
              busy ||
              key != _currentCandidateKey) {
            return;
          }
          _rowCache = LazyQuoteList(sortedWires);
          _rowCacheKey =
              '$key\u0001${set.total}\u0001${set.quotes.length}\u0001${f.sort}\u0001${f.mashhadFirst}';
        }
        candidates = set;
        _candidateKey = key;
        await AppLogger.instance
            .checkpoint('candidate_index_ready', rows: set.total);
        _notify();
      } catch (e, stack) {
        AppLogger.instance.capture(e, stack, section: 'candidates');
      } finally {
        if (_preparingCandidateKey == key) {
          _preparingCandidateKey = '';
          _preparingFuture = null;
        }
      }
    }();
    _preparingFuture = run;
    return run;
  }

  List<Quote> _filtered = [];
  String _filterKey = '', _filteredCity = '';
  bool filtering = false;
  String get _currentFilterKey =>
      '${identityHashCode(quotes)}:${filter.cacheKey}:${DateTime.now().millisecondsSinceEpoch ~/ 60000}';
  List<Quote> get filtered {
    if (_filteredCity != selectedCity) {
      _filtered = [];
      _filteredCity = selectedCity;
    }
    final key = _currentFilterKey;
    if (key == _filterKey) {
      return _filtered;
    }
    if (quotes.length <= 200) {
      _filtered = filter.apply(quotes, DateTime.now());
      _filterKey = key;
    } else if (!filtering) {
      filtering = true;
      unawaited(_updateFiltered());
    }
    return _filtered;
  }

  Future<List<Map<String, Object?>>?> _sortCandidateWiresAsync(
    List<Map<String, Object?>> wires, {
    required String basis,
    required String sort,
    required bool mashhadFirst,
    required bool Function() cancelled,
  }) async {
    final n = wires.length;
    if (n <= 2000) return _sortCandidateWires(wires);
    final desc = sort == 'desc';
    final groups = List<String>.filled(n, '');
    final prices = List<double?>.filled(n, null);
    var i = 0;
    while (i < n) {
      if (cancelled()) return null;
      final sw = Stopwatch()..start();
      final end = (i + 1000).clamp(0, n);
      while (i < end) {
        final chunkEnd = (i + 64).clamp(0, end);
        for (; i < chunkEnd; i++) {
          groups[i] = storedRowComparisonGroup(wires[i], basis);
          prices[i] = storedRowTomanFor(wires[i], basis);
        }
        if (sw.elapsedMilliseconds >= 5) break;
      }
      if (i < n) await Future<void>.delayed(Duration.zero);
    }
    if (cancelled()) return null;

    final buckets = <String, List<int>>{};
    for (var j = 0; j < n; j++) {
      (buckets[groups[j]] ??= []).add(j);
    }
    final groupKeys = buckets.keys.toList()..sort();
    final out = <Map<String, Object?>>[];
    final sw = Stopwatch()..start();
    for (final gKey in groupKeys) {
      if (cancelled()) return null;
      final idx = buckets[gKey]!;
      idx.sort((ia, ib) {
        final a = wires[ia], b = wires[ib];
        if (mashhadFirst) {
          final p = (a['seller_city'] == 'مشهد' ? 0 : 1)
              .compareTo(b['seller_city'] == 'مشهد' ? 0 : 1);
          if (p != 0) return p;
        }
        final pa = prices[ia], pb = prices[ib];
        if (pa == null && pb == null) {
          return (a['title'] as String? ?? '')
              .compareTo(b['title'] as String? ?? '');
        }
        if (pa == null) return 1;
        if (pb == null) return -1;
        final cmp = pa.compareTo(pb);
        final dir = desc ? -cmp : cmp;
        return dir != 0 ? dir : '${a['id']}'.compareTo('${b['id']}');
      });
      for (final j in idx) {
        out.add(wires[j]);
      }
      if (sw.elapsedMilliseconds >= 5) {
        await Future<void>.delayed(Duration.zero);
        sw
          ..reset()
          ..start();
      }
    }
    return out;
  }

  Future<void> _updateFiltered() async {
    await Future<void>.delayed(Duration.zero);
    _notify();
    try {
      while (!disposed) {
        final key = _currentFilterKey;
        final watch = Stopwatch()..start();
        final snapshot = quotes;
        final List<Quote> result;
        if (snapshot.length <= 2000) {
          result = await compute(_filterInBackground,
              {'quotes': snapshot, 'filter': filter, 'now': DateTime.now()});
        } else {
          final sliced = await _applyFilterSliced(
            snapshot,
            filter,
            DateTime.now(),
            cancelled: () => disposed || key != _currentFilterKey,
          );
          if (sliced == null) {
            if (disposed) return;
            continue;
          }
          result = sliced;
        }
        if (disposed) return;
        if (key != _currentFilterKey) continue;
        _filtered = result;
        _filterKey = key;
        await AppLogger.instance.record('filter', 'completed', {
          'rows': snapshot.length,
          'matches': result.length,
          'elapsedMs': watch.elapsedMilliseconds
        });
        break;
      }
    } catch (e, stack) {
      AppLogger.instance.capture(e, stack, section: 'filter');
    } finally {
      filtering = false;
      _notify();
    }
  }

  static Future<List<Quote>?> _applyFilterSliced(
    List<Quote> snapshot,
    MarketFilter filter,
    DateTime now, {
    required bool Function() cancelled,
  }) async {
    final matched = <Quote>[];
    var i = 0;
    final n = snapshot.length;
    while (i < n) {
      if (cancelled()) return null;
      final sw = Stopwatch()..start();
      final end = (i + 1000).clamp(0, n);
      while (i < end) {
        final chunkEnd = (i + 64).clamp(0, end);
        for (; i < chunkEnd; i++) {
          final q = snapshot[i];
          if (filter.matches(q, now)) matched.add(q);
        }
        if (sw.elapsedMilliseconds >= 5) break;
      }
      if (i < n) await Future<void>.delayed(Duration.zero);
    }
    if (cancelled()) return null;
    if (matched.length <= 1) return matched;

    final sort = filter.sort;
    final mashhadFirst = filter.mashhadFirst;
    final basis = filter.basis;
    if (sort == 'latest') {
      matched.sort((a, b) {
        final da = a.marketAt, db = b.marketAt;
        if (da == null && db != null) return 1;
        if (db == null && da != null) return -1;
        final byDate = da == null ? 0 : db!.compareTo(da);
        if (byDate != 0) return byDate;
        if (mashhadFirst) {
          final city = (a.sellerCity == 'مشهد' ? 0 : 1)
              .compareTo(b.sellerCity == 'مشهد' ? 0 : 1);
          if (city != 0) return city;
        }
        return a.id.compareTo(b.id);
      });
      return matched;
    }

    final m = matched.length;
    final groups = List<String>.filled(m, '');
    final prices = List<double?>.filled(m, null);
    var k = 0;
    while (k < m) {
      if (cancelled()) return null;
      final sw = Stopwatch()..start();
      final end = (k + 1000).clamp(0, m);
      while (k < end) {
        final chunkEnd = (k + 64).clamp(0, end);
        for (; k < chunkEnd; k++) {
          final q = matched[k];
          groups[k] = q.comparisonGroup(basis);
          prices[k] = q.tomanFor(basis);
        }
        if (sw.elapsedMilliseconds >= 5) break;
      }
      if (k < m) await Future<void>.delayed(Duration.zero);
    }
    if (cancelled()) return null;

    final buckets = <String, List<int>>{};
    for (var j = 0; j < m; j++) {
      (buckets[groups[j]] ??= []).add(j);
    }
    final groupKeys = buckets.keys.toList()..sort();
    final desc = sort == 'desc';
    final out = <Quote>[];
    final sw = Stopwatch()..start();
    for (final gKey in groupKeys) {
      if (cancelled()) return null;
      final idx = buckets[gKey]!;
      idx.sort((ia, ib) {
        final a = matched[ia], b = matched[ib];
        if (mashhadFirst) {
          final p = (a.sellerCity == 'مشهد' ? 0 : 1)
              .compareTo(b.sellerCity == 'مشهد' ? 0 : 1);
          if (p != 0) return p;
        }
        final pa = prices[ia], pb = prices[ib];
        if (pa == null && pb == null) return a.title.compareTo(b.title);
        if (pa == null) return 1;
        if (pb == null) return -1;
        final c = pa.compareTo(pb);
        final dir = desc ? -c : c;
        return dir != 0 ? dir : a.id.compareTo(b.id);
      });
      for (final j in idx) {
        out.add(matched[j]);
      }
      if (sw.elapsedMilliseconds >= 5) {
        await Future<void>.delayed(Duration.zero);
        sw
          ..reset()
          ..start();
      }
    }
    return out;
  }

  bool _quotesLoaded = false;

  /// Every offer row stored on the device (`latest`, current or not). The
  /// header shows this number: [quotes] holds only the rows that are in a
  /// source's current list, so its length is not "what is saved" and may
  /// legitimately go down when a catalogue drops a product.
  int storedRows = 0;

  /// The number shown as «ردیف ذخیره‌شده». Never below the in-memory rows, so
  /// a controller whose rows were set directly still reads sensibly.
  int get storedRowCount =>
      storedRows > quotes.length ? storedRows : quotes.length;

  Future<void> _syncStates() async {
    states = await store.syncStates();
    try {
      storedRows = await store.latestCount();
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'store');
    }
  }

  Future<void> reload() async {
    quotes = await store.latest();
    _quotesLoaded = true;
    await _syncStates();
    _notify();
    // Only after startup is complete: the index read must never sit in front of
    // the first prices on screen (both share one SQLite connection). A refresh
    // in progress defers both — see `prepareCandidates`.
    if (ready && !busy) {
      unawaited(prepareCandidates());
    }
  }

  void transferState(bool value) {
    transferring = value;
    if (value) {
      _stopDelivery = true;
      _finderTimer?.cancel();
      _finderTimer = null;
    } else if (ready && finderEnabled && !disposed) {
      startFinder();
    }
    _notify();
  }

  /// Quiesces background finder/delivery writes before backup export or merge.
  Future<void> pauseForTransfer() async {
    transferState(true);
    final pendingDelivery = _delivery;
    if (pendingDelivery != null) {
      await pendingDelivery.catchError((Object _) {});
    }
    await finder.flush();
  }

  Future<void> imported() async {
    rangeSession.invalidate();
    discoveredSources.clear();
    await init();
    await scheduleFinder();
    startFinder();
    historyChanged();
  }

  Future<void> setEnabled(String id, bool value) async {
    if (value) {
      enabled.add(id);
    } else {
      enabled.remove(id);
    }
    await store.setSetting('enabled', jsonEncode(enabled.toList()));
    _notify();
  }

  /// One step for every source the list shows: the registered routes, the
  /// channels added by hand or seen in posts, and the ones هوش جستجوگر ۲ got
  /// accepted. «همه روشن» and «همه خاموش» act on all of them together, and
  /// the choice is stored like any other, so a later run keeps it.
  Future<void> setAllEnabled(bool value) async {
    final ids = [for (final e in availableEndpoints) e.id];
    if (value) {
      enabled.addAll(ids);
    } else {
      enabled.removeAll(ids);
    }
    await store.setSetting('enabled', jsonEncode(enabled.toList()));
    unawaited(AppLogger.instance.record('filter',
        value ? 'all_sources_on' : 'all_sources_off', {'sources': ids.length}));
    _notify();
  }

  /// Keeps the searcher scanning while the app is open.
  ///
  /// WorkManager cannot run more often than 15 minutes and Android does not
  /// promise the exact time, so the only way to keep scanning continuously is a
  /// foreground timer. It uses the same refresh (same lease, same rules), never
  /// starts on top of a running refresh, and stops as soon as periodic scanning
  /// is turned off.
  void startForegroundWatch() {
    _watchTimer?.cancel();
    _watchTimer = null;
    if (!autoRefresh || disposed) return;
    _watchTimer = Timer.periodic(Duration(minutes: scanIntervalMinutes), (_) {
      if (disposed || busy || transferring || !autoRefresh || !foreground) {
        return;
      }
      lastWatchScan = DateTime.now();
      unawaited(refresh());
    });
  }

  Future<void> setAuto(bool value) async {
    final previous = autoRefresh;
    autoRefresh = value;
    try {
      await BackgroundScanScheduler.configure(
          enabled: value, intervalMinutes: scanIntervalMinutes);
      await store.setSetting('autoRefresh', '$value');
    } catch (error, stack) {
      autoRefresh = previous;
      AppLogger.instance.capture(error, stack, section: 'background_scan');
      rethrow;
    }
    startForegroundWatch();
    _notify();
  }

  Future<void> setScanInterval(int minutes) async {
    if (![15, 30, 60].contains(minutes)) {
      throw ArgumentError.value(minutes, 'minutes', 'Expected 15, 30, or 60');
    }
    final previous = scanIntervalMinutes;
    scanIntervalMinutes = minutes;
    try {
      if (autoRefresh) {
        await BackgroundScanScheduler.configure(
            enabled: true, intervalMinutes: minutes);
      }
      await store.setSetting('scanIntervalMinutes', '$minutes');
    } catch (error, stack) {
      scanIntervalMinutes = previous;
      AppLogger.instance.capture(error, stack, section: 'background_scan');
      rethrow;
    }
    startForegroundWatch();
    _notify();
  }

  Future<void> refreshBackgroundState() async {
    lastBackgroundScan = await store.setting('lastBackgroundScan');
    lastBackgroundScanCount =
        int.tryParse(await store.setting('lastBackgroundScanCount') ?? '') ?? 0;
    // A background run may have extended the lists or accepted a source.
    if (!externalScanMode && !finder.running && !busy) {
      try {
        await finder.sync();
        await applyFinderAccepted();
      } catch (error, stack) {
        AppLogger.instance.capture(error, stack, section: 'finder');
      }
    }
    _notify();
  }

  Future<void> _publishTail = Future<void>.value();
  bool _publishFailed = false;
  bool _indexStale = false;

  /// Publishes one received source without re-decoding the archive.
  ///
  /// The rows of the source that just arrived replace that source's rows in
  /// memory; every other row is already decoded and is left alone. This is what
  /// keeps a refresh of many sources against a large archive from allocating a
  /// fresh copy of every stored row once per publish.
  Future<void> _publishEndpoint(String endpoint) {
    _publishPending.add(endpoint);
    return _publishFlush ??= _schedulePublish();
  }

  final Set<String> _publishPending = {};
  Future<void>? _publishFlush;
  Completer<void>? _publishHurry;

  /// False once the last source of a refresh is in: nothing more to wait for.
  bool _gather = true;

  /// How long arrivals are gathered before the list is rebuilt once.
  ///
  /// Publishing after every single source rebuilt the whole in-memory list,
  /// invalidated the filter and repainted the screen once per source; with many
  /// sources and a large archive those rebuilds ran back to back and the
  /// interface stopped answering. A small archive still publishes at once.
  Duration get _publishWindow => quotes.length >= 1500
      ? const Duration(milliseconds: 2500)
      : quotes.length >= 300
          ? const Duration(milliseconds: 900)
          : Duration.zero;

  Future<void> _schedulePublish() {
    // Serialize publications, not downloads. Never drop a completed source
    // just because the other network worker is publishing at the same time.
    final next = _publishTail.then((_) async {
      final wait = _publishWindow;
      if (wait > Duration.zero && busy && _gather && !disposed) {
        final hurry = _publishHurry = Completer<void>();
        await Future.any([Future<void>.delayed(wait), hurry.future]);
        _publishHurry = null;
      }
      final batch = _publishPending.toSet();
      _publishPending.clear();
      _publishFlush = null;
      if (disposed || batch.isEmpty) return;
      final fresh = <Quote>[];
      for (final endpoint in batch) {
        fresh.addAll(await store.latestFor(endpoint));
      }
      if (disposed) return;
      quotes = [
        for (final q in quotes)
          if (!batch.contains(q.endpoint)) q,
        ...fresh,
      ];
      await _syncStates();
      _notify();
    });
    // A failed publication must not poison the queue. Reconcile from disk at
    // the end instead; callers still receive the original error.
    _publishTail = next.then<void>((_) {}, onError: (Object e, StackTrace s) {
      _publishFlush = null;
      _publishFailed = true;
    });
    return next;
  }

  DateTime _lastProgress = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _progressTimer;

  /// Progress of a running refresh, announced at most a few times a second.
  /// Every announcement rebuilds the visible page, so one per finished source
  /// is too many when sources finish in bursts.
  void _progress() {
    const gap = Duration(milliseconds: 350);
    final now = DateTime.now();
    if (now.difference(_lastProgress) >= gap) {
      _lastProgress = now;
      _notify();
      return;
    }
    _progressTimer ??= Timer(gap, () {
      _progressTimer = null;
      _lastProgress = DateTime.now();
      _notify();
    });
  }

  Future<void> setScanMode(bool external) async {
    if (busy || transferring || disposed) {
      throw StateError('اسکن در حال اجراست.');
    }
    externalScanMode = external;
    // حالت خارجی فقط فید سرور را می‌خواند (منابع داخلی همه خاموش)؛ حالت
    // داخلی همه منابع را دوباره روشن می‌کند.
    await setAllEnabled(!external);
    if (external) {
      _finderTimer?.cancel();
      _finderTimer = null;
      _stopDelivery = true;
      final handing = _delivery;
      if (handing != null) await handing;
      while (finder.running && !disposed) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    await store.setSetting('scan.mode', external ? 'external' : 'internal');
    _finderTimer?.cancel();
    _finderTimer = null;
    try {
      await BackgroundScanScheduler.configureFinder(
          enabled: !external && finderEnabled);
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'finder');
    }
    if (!external && finderEnabled) startFinder();
    startForegroundWatch();
    _notify();
  }

  /// مالیات نمایشیِ تب‌های قیمت و رنج؛ پیش‌فرض خاموش با ۱۳ درصد.
  Future<void> setTax({required bool enabled, required double percent}) async {
    taxEnabled = enabled;
    taxPercent = percent.clamp(0, 100).toDouble();
    TaxPolicy.enabled = taxEnabled;
    TaxPolicy.percent = taxPercent;
    await store.setSettings({
      'tax.enabled': '$taxEnabled',
      'tax.percent': '$taxPercent',
    });
    _notify();
  }

  Future<void> setExternalScannerUrl(String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority) {
      throw const FormatException('نشانی اسکنر باید HTTPS معتبر باشد.');
    }
    externalScannerUrl = value.trim();
    await store.setSettings({
      'external.scanner.url': externalScannerUrl,
      'external.cursor': '',
    });
    _notify();
  }

  static Map<String, DateTime> decodeScannedAtMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, DateTime>{};
      for (final e in decoded.entries) {
        final dt = DateTime.tryParse('${e.value ?? ''}')?.toUtc();
        if (dt != null) out['${e.key}'] = dt;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> setSkipScannedMode(bool enabled) async {
    skipScannedMode = enabled;
    await store.setSetting('scan.skipMode', '$enabled');
    _notify();
  }

  Future<void> setSkipScannedHours(int hours) async {
    skipScannedHours = hours.clamp(1, 168);
    await store.setSetting('scan.skipHours', '$skipScannedHours');
    _notify();
  }

  Future<void> clearScannedHistory() async {
    scannedAtMap = {};
    _scannedPersistTail = _scannedPersistTail
        .then((_) => store.setSetting('scan.scannedAtMap', '{}'))
        .catchError((Object _) {});
    await _scannedPersistTail;
    _notify();
  }

  static bool _isEmptyContentFormatError(Object error) =>
      error is FormatException &&
      error.message.startsWith('متن پیام/ردیف قیمت در پاسخ عمومی پیدا نشد');

  Future<void> _recordSourceScanned(String endpointId) async {
    scannedAtMap[endpointId] = DateTime.now().toUtc();
    final snapshot = jsonEncode({
      for (final e in scannedAtMap.entries) e.key: e.value.toIso8601String(),
    });
    _scannedPersistTail = _scannedPersistTail
        .then((_) => store.setSetting('scan.scannedAtMap', snapshot))
        .catchError((Object _) {});
    await _scannedPersistTail;
  }

  int countFreshScanned(Iterable<String> ids, {DateTime? now}) {
    final nowUtc = (now ?? DateTime.now()).toUtc();
    final window = skipScannedWindow;
    var count = 0;
    for (final id in ids) {
      final scanned = scannedAtMap[id] ??
          DateTime.tryParse('${states[id]?['success_at'] ?? ''}')?.toUtc();
      if (scanned != null && nowUtc.difference(scanned) < window) {
        count++;
      }
    }
    return count;
  }

  static ({List<SourceEndpoint> queue, int skippedFresh}) planRefreshQueue(
    List<SourceEndpoint> raw,
    Map<String, Map<String, Object?>> sync, {
    required bool skipFresh,
    Duration freshWindow = defaultFreshSkipWindow,
    Map<String, DateTime> scannedAt = const {},
    bool preserveSourceOrder = false,
    DateTime? now,
  }) {
    final nowUtc = (now ?? DateTime.now()).toUtc();
    if (preserveSourceOrder) {
      final ordered = <SourceEndpoint>[];
      var skippedFresh = 0;
      for (final e in raw) {
        final ok = DateTime.tryParse('${sync[e.id]?['success_at'] ?? ''}')
            ?.toUtc();
        final lastScan = scannedAt[e.id]?.toUtc() ?? ok;
        if (skipFresh &&
            lastScan != null &&
            nowUtc.difference(lastScan) < freshWindow) {
          skippedFresh++;
          continue;
        }
        ordered.add(e);
      }
      return (queue: ordered, skippedFresh: skippedFresh);
    }

    final unseen = <SourceEndpoint>[];
    final failedBefore = <({SourceEndpoint ep, DateTime? tried})>[];
    final stale = <({SourceEndpoint ep, DateTime ok})>[];
    var skippedFresh = 0;

    for (final e in raw) {
      final row = sync[e.id];
      final ok = DateTime.tryParse('${row?['success_at'] ?? ''}')?.toUtc();
      final tried =
          DateTime.tryParse('${row?['attempted_at'] ?? ''}')?.toUtc();
      final lastScan = scannedAt[e.id]?.toUtc() ?? ok;
      if (skipFresh &&
          lastScan != null &&
          nowUtc.difference(lastScan) < freshWindow) {
        skippedFresh++;
        continue;
      }
      if (ok != null) {
        stale.add((ep: e, ok: ok));
      } else if (tried == null) {
        unseen.add(e);
      } else {
        failedBefore.add((ep: e, tried: tried));
      }
    }
    failedBefore.sort((a, b) =>
        (a.tried ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true))
            .compareTo(
                b.tried ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)));
    stale.sort((a, b) => a.ok.compareTo(b.ok));
    return (
      queue: [
        ...unseen,
        ...failedBefore.map((x) => x.ep),
        ...stale.map((x) => x.ep),
      ],
      skippedFresh: skippedFresh,
    );
  }

  Future<void> _refreshExternal({bool forceAll = false}) async {
    refreshBlockedReason = '';
    if (busy || transferring || disposed) {
      refreshBlockedReason = busy ? 'نوسازی همین حالا در حال اجراست.' : '';
      _notify();
      return;
    }
    String? lease;
    try {
      lease = await store.acquireRefreshLock();
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'refresh_lock');
      refreshBlockedReason =
          'قفل نوسازی در آرشیو خوانده نشد؛ بعداً دوباره تلاش کنید.';
      _notify();
      return;
    }
    if (lease == null || busy || transferring || disposed) {
      if (lease != null) await store.releaseRefreshLock(lease);
      refreshBlockedReason =
          'نوسازی دیگری در حال اجراست؛ پس از پایان دوباره تلاش کنید.';
      _notify();
      return;
    }
    busy = true;
    _refreshHeartbeat?.cancel();
    _refreshHeartbeat = Timer.periodic(MarketStore.refreshLockHeartbeat,
        (_) => unawaited(store.renewRefreshLock(lease!)));
    rangeSession.invalidate();
    RangeWorker.shared.dispose();
    candidates = null;
    _candidateKey = '';
    _rowCache = null;
    _rowCacheKey = '';
    _filtered = [];
    _filterKey = '';
    _publishFailed = false;
    historyRevision++;
    finished = 0;
    externalTotalSources = 0;
    refreshTotal = 0;
    refreshSkipped = 0;
    _notify();
    try {
      if (!_quotesLoaded) await reload();
      final batch = await ExternalScanner.fetchSources(client.client,
          url: externalScannerUrl);
      final sync = await store.syncStates();
      final plan = planRefreshQueue(
        batch.sources,
        sync,
        skipFresh: !forceAll,
        freshWindow:
            skipScannedMode ? skipScannedWindow : defaultFreshSkipWindow,
        scannedAt: scannedAtMap,
        preserveSourceOrder: skipScannedMode,
      );
      final queue = plan.queue;
      refreshSkipped = plan.skippedFresh;
      externalTotalSources = queue.length;
      refreshTotal = queue.length;
      _notify();

      if (batch.sources.isEmpty) {
        refreshBlockedReason = 'سرور هنوز منبع قابل‌خواندنی کشف نکرده است.';
      } else if (queue.isEmpty && refreshSkipped > 0) {
        refreshBlockedReason = skipScannedMode
            ? 'همهٔ $refreshSkipped منبع در $skipScannedHours ساعت اخیر اسکن شده‌اند؛ اسکن بعدی پس از پایان این بازه از منبع اول شروع می‌شود (برای اسکن فوری از ابتدا، دکمه نوسازی را نگه دارید).'
            : 'همهٔ $refreshSkipped منبع در ۳۰ دقیقه اخیر به‌روزرسانی شده‌اند؛ برای نوسازی اجباری از ابتدا، دکمه نوسازی را نگه دارید.';
      } else {
        var index = 0;
        Future<void> worker() async {
          while (index < queue.length && !disposed) {
            final e = queue[index++];
            try {
              final fetched =
                  await client.fetch(e, windowDays: discoveryDays);
              final data = await readPhotos(fetched,
                  defaultCurrency: e.defaultCurrency);
              final found = data.isEmpty
                  ? const SearcherResult([])
                  : await Searcher.processAsync(data,
                      now: DateTime.now(),
                      windowDays: discoveryDays,
                      resolver: MapsResolver(client.client));
              if (found.quotes.isEmpty) {
                await store.note(
                    e.id,
                    data.isEmpty
                        ? 'متن پیام/ردیف قیمت در پاسخ عمومی پیدا نشد؛ داده قبلی حفظ شد.'
                        : 'ردیف قابل‌ثبت نبود (بیرون از بازه: ${found.outOfWindow} • '
                            'بی‌قیمت/بی‌محصول: ${found.noise})؛ داده قبلی حفظ شد.');
                await _recordSourceScanned(e.id);
              } else {
                await store.saveSnapshot(e.id, found.quotes,
                    replaceMissing: client.complete[e.id] ?? false);
                await _recordSourceScanned(e.id);
                _indexStale = true;
                historyRevision++;
                endpointRevisions.update(e.id, (n) => n + 1,
                    ifAbsent: () => 1);
                unawaited(_publishEndpoint(e.id).catchError((Object _) {}));
              }
            } catch (error, stack) {
              AppLogger.instance.capture(error, stack, section: 'source');
              await store.failure(
                  e.id,
                  error is FormatException
                      ? error.message
                      : 'خطا در اتصال/مهلت دریافت؛ داده قبلی حفظ شد.');
              if (_isEmptyContentFormatError(error)) {
                await _recordSourceScanned(e.id);
              }
            }
            finished++;
            _progress();
            await Future<void>.delayed(const Duration(milliseconds: 450));
          }
        }

        await Future.wait([worker(), worker()]);
      }
      await store.setSetting(
          'lastRefresh', DateTime.now().toUtc().toIso8601String());
      await AppLogger.instance.record('network', 'external_refresh_complete', {
        'serverSources': batch.totalFromServer,
        'readableSources': queue.length,
        'completed': finished,
      });
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'external_scanner');
      refreshBlockedReason = error is FormatException
          ? error.message
          : 'دریافت فهرست منابع از سرور انجام نشد؛ داده ذخیره‌شده حفظ شد.';
    } finally {
      try {
        if (_indexStale) {
          rangeSession.invalidate();
          _indexStale = false;
        }
        _progressTimer?.cancel();
        _progressTimer = null;
        _gather = false;
        if (!(_publishHurry?.isCompleted ?? true)) _publishHurry!.complete();
        await _publishTail;
        if (_publishFlush != null) await _publishTail;
        _gather = true;
        if (_publishFailed || !_quotesLoaded) {
          await reload();
        } else {
          await _syncStates();
          _notify();
        }
      } finally {
        _refreshHeartbeat?.cancel();
        _refreshHeartbeat = null;
        try {
          await store.releaseRefreshLock(lease);
        } catch (_) {}
        lastRefreshAt =
            DateTime.tryParse(await store.setting('lastRefresh') ?? '')
                ?.toLocal();
        busy = false;
        _notify();
        unawaited(prepareCandidates());
      }
    }
  }

  Future<void> refresh({bool forceAll = false}) async {
    refreshBlockedReason = '';
    if (busy || transferring || disposed) {
      refreshBlockedReason = busy ? 'نوسازی همین حالا در حال اجراست.' : '';
      _notify();
      return;
    }
    // A hand-over of the list builder holds the same lock for a moment; the
    // refresh asks it to stop and waits, rather than telling the user that
    // "another refresh is running".
    final handing = _delivery;
    if (handing != null) {
      _stopDelivery = true;
      await handing;
      if (busy || disposed) return;
    }
    if (externalScanMode) {
      await _refreshExternal(forceAll: forceAll);
      return;
    }
    String? refreshLock;
    try {
      refreshLock = await store.acquireRefreshLock();
    } catch (error, stack) {
      AppLogger.instance.capture(error, stack, section: 'refresh_lock');
      refreshBlockedReason =
          'قفل نوسازی در آرشیو خوانده نشد؛ بعداً دوباره تلاش کنید.';
      _notify();
      return;
    }
    if (refreshLock == null || busy || transferring || disposed) {
      if (refreshLock != null) await store.releaseRefreshLock(refreshLock);
      if (refreshLock == null && !busy) {
        // Another run holds the lock. Say how long it lasts instead of doing
        // nothing: a 30-minute silent wait was read by the user as "the button
        // stopped working".
        final until = await store.refreshLockHolderExpiry();
        final minutes = until == null
            ? 0
            : until.difference(DateTime.now()).inMinutes +
                (until.difference(DateTime.now()).inSeconds % 60 > 0 ? 1 : 0);
        refreshBlockedReason = minutes <= 0
            ? 'نوسازی دیگری در حال اجراست؛ یک دقیقه دیگر دوباره تلاش کنید.'
            : 'نوسازی دیگری در حال اجراست؛ $minutes دقیقه تا آزادشدن قفل.';
      }
      _notify();
      return;
    }
    busy = true;
    // Keep our own lease alive while the scan runs; a refresh that dies leaves
    // the lock to expire instead of blocking the next one for half an hour.
    _refreshHeartbeat?.cancel();
    _refreshHeartbeat = Timer.periodic(MarketStore.refreshLockHeartbeat,
        (_) => unawaited(store.renewRefreshLock(refreshLock!)));
    // Drop retained answers and worker copies BEFORE allocating the next
    // archive. A refresh must not hold the old and new indices concurrently.
    rangeSession.invalidate();
    RangeWorker.shared.dispose();
    candidates = null;
    _candidateKey = '';
    _rowCache = null;
    _rowCacheKey = '';
    _filtered = [];
    _filterKey = '';
    _publishFailed = false;
    historyRevision++;
    unawaited(AppLogger.instance
        .record('network', 'refresh_started', {'sources': enabled.length}));
    finished = 0;
    refreshTotal = 0;
    refreshSkipped = 0;
    _notify();
    final sync = await store.syncStates();
    final planned = planRefreshQueue(
      availableEndpoints.where((e) => enabled.contains(e.id)).toList(),
      sync,
      skipFresh: !forceAll && skipScannedMode,
      freshWindow: skipScannedWindow,
      scannedAt: scannedAtMap,
      preserveSourceOrder: skipScannedMode,
    );
    final queue = planned.queue;
    refreshSkipped = planned.skippedFresh;
    refreshTotal = queue.length;
    // The completed lists of هوش جستجوگر ۲ are handed over here, a few entries
    // per refresh: each is read by the same reader and judged by the same
    // searcher as every other source, and only one that yields a valid row
    // becomes a route of the app.
    final handoff = <String, String>{};
    if (finderEnabled) {
      try {
        await finder.sync();
        final queuedIds = {for (final e in queue) e.id};
        final queuedKeys = {
          for (final e in availableEndpoints) endpointCanonicalKey(e)
        };
        var front = 0;
        var prunedDuplicate = false;
        for (final h in finder.handoffBatch(limit: 12)) {
          final cKey = endpointCanonicalKey(h.endpoint);
          if (!queuedKeys.contains(cKey) && queuedIds.add(h.endpoint.id)) {
            queuedKeys.add(cKey);
            // First in the queue: the user sees what the lists brought before
            // the long tail of ordinary sources.
            queue.insert(front++, h.endpoint);
            handoff[h.endpoint.id] = h.entry.key;
          } else {
            // Already a route of the app: remove duplicate instead of listing twice.
            finder.state.discard(h.entry);
            prunedDuplicate = true;
          }
        }
        if (prunedDuplicate) await finder.save();
      } catch (error, stack) {
        AppLogger.instance.capture(error, stack, section: 'finder');
      }
    }
    refreshTotal = queue.length;
    if (queue.isEmpty && refreshSkipped > 0) {
      refreshBlockedReason =
          'همهٔ $refreshSkipped منبع در $skipScannedHours ساعت اخیر اسکن شده‌اند؛ اسکن بعدی پس از پایان این بازه از منبع اول شروع می‌شود (برای اسکن فوری از ابتدا، دکمه نوسازی را نگه دارید).';
    }
    _notify();
    Future<void> answer(SourceEndpoint e, int rows, String note) async {
      final key = handoff[e.id];
      if (key == null) return;
      try {
        await finder.verdict(key, rows: rows, note: note);
        if (rows > 0) await applyFinderAccepted();
      } catch (error, stack) {
        AppLogger.instance.capture(error, stack, section: 'finder');
      }
    }

    var index = 0;
    Future<void> worker() async {
      while (index < queue.length && !disposed) {
        final e = queue[index++];
        try {
          final fetched = await client.fetch(e, windowDays: discoveryDays);
          // A price list published only as a picture is read here, automatically.
          final data =
              await readPhotos(fetched, defaultCurrency: e.defaultCurrency);
          // One searcher decides what may enter the archive: inside the parent
          // window, about a product, with its place resolved and one copy of
          // each offer. A source that yields nothing usable keeps its previous
          // rows instead of being wiped by prose.
          final found = data.isEmpty
              ? const SearcherResult([])
              : await Searcher.processAsync(data,
                  now: DateTime.now(),
                  windowDays: discoveryDays,
                  resolver: MapsResolver(client.client));
          if (found.quotes.isEmpty) {
            await AppLogger.instance.record('search', 'no_rows', {
              'endpoint': e.id,
              'noise': found.noise,
              'outOfWindow': found.outOfWindow,
            });
            if (handoff.containsKey(e.id)) {
              // A list entry that gave no valid row is not a route yet: the
              // reason stays on the entry and nothing is written for it.
              await answer(
                  e,
                  0,
                  data.isEmpty
                      ? 'ردیف قیمت در صفحه عمومی پیدا نشد'
                      : 'ردیف قابل‌ثبت نبود (بیرون از بازه: ${found.outOfWindow} • '
                          'بی‌قیمت/بی‌محصول: ${found.noise})');
              finished++;
              _progress();
              continue;
            }
            // Rows are kept, but the source says why nothing new appeared.
            await store.note(
                e.id,
                data.isEmpty
                    ? 'متن پیام/ردیف قیمت در پاسخ عمومی پیدا نشد؛ داده قبلی حفظ شد.'
                    : 'ردیف قابل‌ثبت نبود (بیرون از بازه: ${found.outOfWindow} • '
                        'بی‌قیمت/بی‌محصول: ${found.noise})؛ داده قبلی حفظ شد.');
            await _recordSourceScanned(e.id);
            finished++;
            _progress();
            continue;
          }
          await store.saveSnapshot(e.id, found.quotes,
              replaceMissing: client.complete[e.id] ?? false);
          await _recordSourceScanned(e.id);
          // Fresh rows are derived at write time; drop the previous answers.
          // The index itself is rebuilt once, when the refresh finishes.
          _indexStale = true;
          await answer(e, found.quotes.length,
              'هوش جستجوگر ۱: ${found.quotes.length} ردیف معتبر');
          final seen = client.discoveries[e.id] ?? const <SourceEndpoint>[];
          await rememberSources(seen);
          // The channels a source names in its own posts are candidates for
          // the lists as well; they are read and judged like any other.
          if (finderEnabled && seen.isNotEmpty) {
            try {
              await finder.offerLinks(seen.map((x) => x.url), from: e.url);
            } catch (error, stack) {
              AppLogger.instance.capture(error, stack, section: 'finder');
            }
          }
          historyRevision++;
          endpointRevisions.update(e.id, (n) => n + 1, ifAbsent: () => 1);
          // Publish this source's own rows immediately; all-ON must not wait for
          // the slowest source before showing the first received prices, and the
          // rest of the archive is not re-read to do it.
          // The worker does not wait for the screen: arrivals are gathered and
          // shown together, and a failed publication is reconciled from disk
          // when the refresh ends.
          unawaited(_publishEndpoint(e.id).catchError((Object _) {}));
        } catch (error, stack) {
          AppLogger.instance.capture(error, stack, section: 'source');
          if (handoff.containsKey(e.id)) {
            if (error is FormatException) {
              await answer(e, 0, error.message);
            } else {
              final key = handoff[e.id];
              if (key != null) {
                try {
                  await finder.deferNetwork(key,
                      note: 'خطا در اتصال/مهلت دریافت؛ تلاش مجدد');
                } catch (err, st) {
                  AppLogger.instance.capture(err, st, section: 'finder');
                }
              }
            }
          } else {
            await store.failure(
                e.id,
                error is FormatException
                    ? error.message
                    : 'خطا در اتصال/مهلت دریافت؛ داده قبلی حفظ شد.');
            if (_isEmptyContentFormatError(error)) {
              await _recordSourceScanned(e.id);
            }
          }
        }
        finished++;
        _progress();
        // Low concurrency, no login/CAPTCHA bypass or aggressive retries.
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    }

    try {
      // A direct refresh before init must preserve untouched cached sources too.
      if (!_quotesLoaded) await reload();
      await AppLogger.instance.checkpoint('refresh_fetch', rows: quotes.length);
      await Future.wait([worker(), worker()]);
      await AppLogger.instance
          .checkpoint('refresh_sources_saved', rows: quotes.length);
      await store.setSetting(
          'lastRefresh', DateTime.now().toUtc().toIso8601String());
    } finally {
      try {
        if (_indexStale) {
          rangeSession.invalidate();
          _indexStale = false;
        }
        _progressTimer?.cancel();
        _progressTimer = null;
        // Nothing is left to gather: publish what has arrived now.
        _gather = false;
        if (!(_publishHurry?.isCompleted ?? true)) _publishHurry!.complete();
        await _publishTail;
        if (_publishFlush != null) await _publishTail;
        _gather = true;
        if (_publishFailed || !_quotesLoaded) {
          await reload();
        } else {
          // Every successful source is already decoded; do not allocate another
          // full archive just to publish the final status (including failures).
          await _syncStates();
          _notify();
        }
        await AppLogger.instance
            .checkpoint('refresh_publish_complete', rows: quotes.length);
        unawaited(AppLogger.instance.record('network', 'refresh_complete',
            {'completed': finished, 'cachedRows': quotes.length}));
      } finally {
        _refreshHeartbeat?.cancel();
        _refreshHeartbeat = null;
        try {
          await store.releaseRefreshLock(refreshLock);
        } finally {
          lastRefreshAt =
              DateTime.tryParse(await store.setting('lastRefresh') ?? '')
                  ?.toLocal();
          busy = false;
          _notify();
          unawaited(prepareCandidates());
          if (finderEnabled && !disposed && handoff.isNotEmpty) {
            unawaited(finder
                .ensureSearchingWhenQueueEmpty(drainedJustNow: true)
                .then((started) {
              if (started && !disposed) {
                startFinder(first: const Duration(milliseconds: 500));
              }
            }).catchError((Object _) {}));
          }
        }
      }
    }
  }

  /// Reads the pictures the fetched posts carry (delegates to the one shared
  /// pipeline, so the background scan behaves identically).
  Future<List<Quote>> readPhotos(List<Quote> rows,
      {String defaultCurrency = 'نامشخص'}) async {
    final batch = await readPostPhotos(rows, photoScanner,
        defaultCurrency: defaultCurrency, cancelled: () => disposed);
    photosScanned += batch.read;
    if (batch.read > 0 || batch.failed > 0) {
      photoReport = 'تصویر خوانده‌شده: ${batch.read}'
          '${batch.failed == 0 ? '' : ' • خوانده‌نشده: ${batch.failed}'}';
    }
    return batch.rows;
  }

  @override
  void dispose() {
    disposed = true;
    _networkSub?.cancel();
    _networkSub = null;
    _watchTimer?.cancel();
    _watchTimer = null;
    _finderTimer?.cancel();
    _finderTimer = null;
    _refreshHeartbeat?.cancel();
    _refreshHeartbeat = null;
    _progressTimer?.cancel();
    _progressTimer = null;
    if (!(_publishHurry?.isCompleted ?? true)) _publishHurry!.complete();

    rangeSession.invalidate();
    RangeWorker.shared.dispose();
    client.close();
    super.dispose();
  }
}

List<Quote> _filterInBackground(Map<String, Object> input) =>
    (input['filter'] as MarketFilter)
        .apply(input['quotes'] as List<Quote>, input['now'] as DateTime);
