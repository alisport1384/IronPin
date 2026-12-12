import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'data/controller.dart';
import 'data/background_scan.dart';
import 'data/store.dart';
import 'data/app_logger.dart';
import 'domain/market.dart';
import 'ui/common.dart';
import 'ui/prices_page.dart';
import 'ui/sources_page.dart';
import 'ui/chart_page.dart';
import 'ui/info_page.dart';
import 'ui/range_page.dart';
import 'ui/quick_calculator_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Vazirmatn font / Iran city data'],
        await rootBundle.loadString('assets/THIRD_PARTY_NOTICES.txt'));
  });
  AppLogger.instance.installErrorHandlers();
  await BackgroundScanScheduler.initialize();
  runApp(const IronPinApp());
}

class IronPinApp extends StatelessWidget {
  final MarketController? controller;
  const IronPinApp({super.key, this.controller});
  @override
  Widget build(BuildContext context) => MaterialApp(
      title: 'IronPin | آیرون‌پین',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Vazirmatn',
          colorScheme: ColorScheme.fromSeed(
              seedColor: teal, primary: teal, secondary: ink),
          scaffoldBackgroundColor: const Color(0xfff3f6f8),
          textTheme: ThemeData.light().textTheme.apply(
              fontFamily: 'Vazirmatn', bodyColor: ink, displayColor: ink),
          appBarTheme: const AppBarTheme(
              backgroundColor: ink,
              foregroundColor: Colors.white,
              elevation: 0),
          cardTheme: CardTheme(
              color: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: Color(0xffe2e9ed)))),
          inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: Colors.white,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xffdce4e9))),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xffdce4e9))),
              labelStyle: const TextStyle(fontSize: 12)),
          navigationBarTheme: const NavigationBarThemeData(
              backgroundColor: Colors.white,
              indicatorColor: Color(0xffd8f1ed),
              labelTextStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 11, fontFamily: 'Vazirmatn')))),
      home:
          controller == null ? const Bootstrap() : MarketHome(c: controller!));
}

class Bootstrap extends StatefulWidget {
  const Bootstrap({super.key});
  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  MarketController? controller;
  String? error;
  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    try {
      final store = await MarketStore.open();
      final c = MarketController(store);
      await c.init();
      if (!mounted) {
        c.dispose();
        await store.close();
        return;
      }
      // هوش جستجوگر ۲ starts immediately with the app and activates on every
      // internet connection.
      c.startFinder(first: const Duration(milliseconds: 400));
      unawaited(c.scheduleFinder());
      setState(() => controller = c);
    } catch (e, stack) {
      AppLogger.instance.capture(e, stack, section: 'startup');
      if (mounted) {
        setState(() => error =
            'پایگاه داده یا فایل‌های برنامه باز نشد. فضای خالی دستگاه را بررسی کنید.');
      }
    }
  }

  @override
  void dispose() {
    final c = controller;
    c?.dispose();
    if (c != null) unawaited(c.store.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => controller != null
      ? MarketHome(c: controller!)
      : Scaffold(
          body: Center(
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.factory_outlined, size: 64, color: teal),
                    const SizedBox(height: 20),
                    const Text('IronPin',
                        style: TextStyle(
                            fontSize: 30, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    if (error == null)
                      const CircularProgressIndicator()
                    else
                      Text(error!, textAlign: TextAlign.center)
                  ]))));
}

class MarketHome extends StatefulWidget {
  final MarketController c;
  const MarketHome({super.key, required this.c});
  @override
  State<MarketHome> createState() => _MarketHomeState();
}

class _MarketHomeState extends State<MarketHome> with WidgetsBindingObserver {
  int tab = 1;
  String? chartId;
  Quote? chartQuote;
  final List<Widget?> _pages = List.filled(8, null);
  bool _retentionOpen = false;
  String? _observedMonth;
  Future<void> _checkRetention() async {
    if (_retentionOpen || !widget.c.ready) return;
    _retentionOpen = true;
    try {
      final store = widget.c.store;
      final now = DateTime.now();
      if (!await store.retentionDue(now) || !mounted) return;
      if (await store.historyCount() == 0) {
        await store.decideRetention(clearOld: false, now: now);
        return;
      }
      if (!mounted) return;
      await AppLogger.instance.record('retention', 'monthly_prompt');
      if (!mounted) return;
      final clear = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
                  title: const Text('تاریخچه ماه‌های قبل را نگه داریم؟'),
                  content: Text(
                      'این پرسش هر ماه شمسی، هنگام استفاده از برنامه نمایش داده می‌شود.\n\nپاک‌سازی فقط ثبت‌های پیش از ${dateLabel(MarketStore.retentionCutoff(now), time: false)} را حذف می‌کند؛ آخرین قیمت‌ها، تنظیمات و لاگ‌ها باقی می‌مانند.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('پاک‌سازی تاریخچه قدیمی')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('نگه‌داشتن اطلاعات'))
                  ]));
      if (clear != null) {
        await store.decideRetention(clearOld: clear, now: now);
        if (clear) widget.c.historyChanged();
      }
    } catch (e, stack) {
      AppLogger.instance.capture(e, stack, section: 'retention');
    } finally {
      _retentionOpen = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkRetention());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.c.foreground = state == AppLifecycleState.resumed;
    unawaited(
        AppLogger.instance.record('lifecycle', 'state', {'state': state.name}));
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkRetention());
      unawaited(widget.c.onAppResumed());
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.c,
      builder: (context, _) {
        final c = widget.c;
        final month = MarketStore.retentionMonth(DateTime.now());
        if (c.ready && _observedMonth != month) {
          _observedMonth = month;
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _checkRetention());
        }
        // IndexedStack keeps the tab mounted. Cancel its work when hidden and
        // let it release stale rows on a refresh without starting a new scan.
        if (tab != 0 && _pages[0] != null) {
          _pages[0] = SourcesPage(c: c, active: false);
        }
        // Reuse the exact widget instance for inactive tabs: no eager chart/info builds.
        _pages[tab] = switch (tab) {
          0 => SourcesPage(c: c),
          1 => PricesPage(
              c: c,
              onChart: (q) => setState(() {
                    chartId = q.id;
                    chartQuote = q;
                    tab = 2;
                  })),
          2 => ChartPage(c: c, selectedId: chartId, selectedQuote: chartQuote),
          3 => RangePage(
              c: c,
              onChart: (q) => setState(() {
                    chartId = q.id;
                    chartQuote = q;
                    tab = 2;
                  })),
          4 => const QuickCalculatorView(workbookOnly: true),
          5 =>
            const QuickCalculatorView(workbookOnly: true, manualEditMode: true),
          6 => const QuickCalculatorView(),
          _ => InfoPage(c: c),
        };
        return Scaffold(
          appBar: AppBar(
              title: Row(children: [
                Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                        color: teal, borderRadius: BorderRadius.circular(9)),
                    child: const Icon(Icons.view_in_ar, size: 23)),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      const Text('آیرون‌پین',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 19)),
                      Text(_headerSubtitle(c),
                          style: const TextStyle(
                              fontSize: 10, color: Colors.white70),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis)
                    ]))
              ]),
              actions: [
                GestureDetector(
                    onLongPress: c.busy || c.transferring
                        ? null
                        : () async {
                            await c.refresh(forceAll: true);
                            if (!context.mounted) return;
                            final reason = c.refreshBlockedReason;
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                duration: const Duration(seconds: 5),
                                content: Text(reason.isEmpty
                                    ? 'نوسازی کامل همه منابع انجام شد.'
                                    : reason)));
                          },
                    child: IconButton(
                        tooltip: 'نوسازی قیمت‌ها',
                        // Say what happened. A blocked refresh used to return
                        // silently, so the button looked broken once the archive
                        // had data.
                        onPressed: c.busy || c.transferring
                            ? null
                            : () async {
                                await c.refresh();
                                if (!context.mounted) return;
                                final reason = c.refreshBlockedReason;
                                final summary = reason.isNotEmpty
                                    ? reason
                                    : c.refreshSkipped > 0
                                        ? c.skipScannedMode
                                            ? 'نوسازی انجام شد (${fmt(c.refreshTotal)} منبع بررسی شد • ${fmt(c.refreshSkipped)} منبع اسکن‌شده در ${fmt(c.skipScannedHours)} ساعت اخیر رد شد).'
                                            : 'نوسازی انجام شد (${fmt(c.refreshTotal)} منبع بررسی شد • ${fmt(c.refreshSkipped)} منبع تازه رد شد).'
                                        : 'نوسازی انجام شد.';
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                        duration: const Duration(seconds: 5),
                                        content: Text(summary)));
                              },
                        icon: c.busy
                            ? const RepaintBoundary(
                                child: SizedBox(
                                    height: 21,
                                    width: 21,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white70)))
                            : const Icon(Icons.sync))),
                const SizedBox(width: 8)
              ],
              bottom: PreferredSize(
                  preferredSize: Size.fromHeight(c.busy ? 32 : 26),
                  child: Column(children: [
                    Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Row(children: [
                          Icon(c.busy ? Icons.downloading : Icons.storage,
                              size: 12, color: const Color(0xff7bddca)),
                          const SizedBox(width: 7),
                          Expanded(
                              child: Text(
                                  c.busy
                                      ? (c.externalScanMode
                                          ? (c.refreshTotal > 0
                                              ? 'اسکن منابع سرور ${fmt(c.finished)} / ${fmt(c.refreshTotal)}'
                                              : c.externalTotalSources > 0
                                                  ? 'اسکن منابع سرور ${fmt(c.finished)} / ${fmt(c.externalTotalSources)}'
                                                  : 'دریافت فهرست منابع از سرور')
                                          : 'دریافت منابع ${fmt(c.finished)} / ${fmt(c.refreshTotal > 0 ? c.refreshTotal : c.enabled.length)}')
                                      : (c.externalScanMode
                                          ? '${fmt(c.storedRowCount)} ردیف ذخیره‌شده • ${fmt(c.quotes.length)} فعال • منابع سرور'
                                          : '${fmt(c.storedRowCount)} ردیف ذخیره‌شده روی دستگاه • ${fmt(c.quotes.length)} فعال'),
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 10),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis)),
                          Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                  color: Colors.white10,
                                  borderRadius: BorderRadius.circular(6)),
                              child: Text(
                                  c.externalScanMode
                                      ? 'منابع سرور'
                                      : 'بدون سرور',
                                  style: const TextStyle(
                                      fontSize: 10, color: Colors.white60)))
                        ])),
                    if (c.busy)
                      const RepaintBoundary(
                          child: LinearProgressIndicator(
                              minHeight: 2,
                              backgroundColor: ink,
                              color: Color(0xff7bddca)))
                  ]))),
          body: SafeArea(
              child: IndexedStack(index: tab, children: [
            for (final page in _pages) page ?? const SizedBox.shrink()
          ])),
          bottomNavigationBar: NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) {
                unawaited(AppLogger.instance
                    .record('navigation', 'tab', {'index': i}));
                setState(() => tab = i);
              },
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.search_outlined),
                    selectedIcon: Icon(Icons.search),
                    label: 'منابع'),
                NavigationDestination(
                    icon: Icon(Icons.storefront_outlined),
                    selectedIcon: Icon(Icons.storefront),
                    label: 'قیمت‌ها'),
                NavigationDestination(
                    icon: Icon(Icons.show_chart), label: 'نمودار'),
                NavigationDestination(
                    icon: Icon(Icons.price_change_outlined), label: 'رنج‌گیری'),
                NavigationDestination(
                    icon: Icon(Icons.calculate_outlined),
                    selectedIcon: Icon(Icons.calculate),
                    label: 'ماشین حساب'),
                NavigationDestination(
                    icon: Icon(Icons.edit_note_outlined),
                    selectedIcon: Icon(Icons.edit_note),
                    label: 'حساب دستی'),
                NavigationDestination(
                    icon: Icon(Icons.scale_outlined),
                    selectedIcon: Icon(Icons.scale),
                    label: 'حساب سریع'),
                NavigationDestination(
                    icon: Icon(Icons.info_outline),
                    selectedIcon: Icon(Icons.info),
                    label: 'اطلاعات')
              ]),
        );
      });
}

/// The second header line: what the app is, plus when the archive was last
/// refreshed. Read from the archive, so it is right after a restart, after a
/// background scan, and after a refresh blocked by another run.
String _headerSubtitle(MarketController c) {
  const base = 'بازار آهن، با منبع روشن';
  final at = c.lastRefreshAt;
  if (at == null) return base;
  return '$base • آخرین نوسازی ${fmtAgo(at)}';
}
