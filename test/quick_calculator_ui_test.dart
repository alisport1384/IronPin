import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ironpin/ui/quick_calculator_view.dart';

void main() {
  testWidgets('bolt uses rebar dimensions and shows 15 cm M16 thread deduction',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView()),
    ));

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('بلت / بولت رزوه‌دار').last);
    await tester.pumpAndSettle();

    Finder field(String label) => find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == label,
        );

    await tester.ensureVisible(field('قطر میلگرد قامه / بولت'));
    await tester.enterText(field('قطر میلگرد قامه / بولت'), '16');
    await tester.ensureVisible(field('طول رزوه'));
    await tester.enterText(field('طول رزوه'), '15');
    await tester.pumpAndSettle();
    expect(find.textContaining('۶۷٫۰۵ گرم از هر بلت'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('workbook catalog exposes tee and joist as selectable products',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView()),
    ));

    final productDropdown = find.byType(DropdownButtonFormField<String>).first;
    await tester.tap(productDropdown);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('سپری'),
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('سپری').last);
    await tester.pumpAndSettle();
    expect(find.text('استفاده از داده‌های کاربرگ اکسل'), findsOneWidget);

    await tester.tap(find.text('استفاده از داده‌های کاربرگ اکسل'));
    await tester.pumpAndSettle();
    expect(find.textContaining('مرجع اکسل (جدا از وزن نظری هندسی)'),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تیرچه / قطعه با وزن هر عدد').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('استفاده از داده‌های کاربرگ اکسل'));
    await tester.pumpAndSettle();
    expect(find.textContaining('مرجع اکسل (جدا از وزن نظری هندسی)'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'manual rebar formula reports comparison with selected workbook row',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView()),
    ));

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('میلگرد').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('استفاده از وزن مرجع جدول'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('استفاده از داده‌های کاربرگ اکسل'));
    await tester.pumpAndSettle();
    expect(find.textContaining('مقادیر کاربرگ اکسل'), findsOneWidget);

    await tester.tap(find.text('استفاده از داده‌های کاربرگ اکسل'));
    await tester.pumpAndSettle();
    expect(find.textContaining('۰٫۰۰۶۱۷'), findsOneWidget);
    expect(find.textContaining('مقایسه با ردیف اکسل'), findsOneWidget);
    expect(find.textContaining('وزن این ردیف:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('beam workbook rows expose manufacturer selection',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView()),
    ));

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تیرآهن IPE').last);
    await tester.pumpAndSettle();
    final excelSwitch = find.text('استفاده از داده‌های کاربرگ اکسل');
    await tester.scrollUntilVisible(
      excelSwitch,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(excelSwitch);
    await tester.pumpAndSettle();
    final factoryLabel = find.text('کارخانه');
    expect(factoryLabel, findsWidgets);
    final factoryDropdown = find.ancestor(
      of: factoryLabel,
      matching: find.byType(DropdownButtonFormField<String>),
    );
    await tester.tap(factoryDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('فایکو').last);
    await tester.pumpAndSettle();
    expect(find.text('فایکو'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('IPE beam table switches between Excel theory and market sample',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView()),
    ));

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تیرآهن IPE').last);
    await tester.pumpAndSettle();

    expect(find.text('وزن این ردیف: ۱۵۴٫۸۰۰ کیلوگرم'), findsOneWidget);
    await tester.tap(find.text('نمونه بازار (غیرهمسان)'));
    await tester.pumpAndSettle();
    expect(find.text('وزن این ردیف: ۱۳۰٫۰۰۰ کیلوگرم'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'calculator shows only workbook rows in Persian with clear lengths',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView(workbookOnly: true)),
    ));

    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.text('استفاده از داده‌های کاربرگ اکسل'), findsNothing);
    expect(find.text('وزن مرجع جدول'), findsNothing);
    expect(find.text('مقادیر ردیف انتخاب‌شده'), findsOneWidget);
    expect(find.textContaining('سانتی‌متر'), findsWidgets);

    await tester.tap(find.byIcon(Icons.search).first);
    await tester.pumpAndSettle();
    final searchField = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.labelText == 'جست‌وجوی نوع، اندازه یا کارخانه');
    await tester.enterText(searchField, 'ضخامت');
    await tester.pumpAndSettle();
    expect(find.textContaining('ضخامت ۰٫۴۰ میلی‌متر'), findsWidgets);
    await tester.tap(find.byTooltip('بستن'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('میلگرد').last);
    await tester.pumpAndSettle();
    expect(find.text('طول دلخواه شاخه'), findsOneWidget);
    expect(find.text('وزن کل شاخه'), findsOneWidget);

    final lengthField = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.labelText == 'طول دلخواه شاخه');
    await tester.enterText(lengthField, '8.5');
    await tester.pumpAndSettle();
    expect(find.text('وزن کل شاخه'), findsOneWidget);
    expect(find.text('۱٫۸۸۷ کیلوگرم'), findsWidgets);
    expect(find.textContaining('mm'), findsNothing);
    expect(find.textContaining('kg'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('workbook rows show requested Persian fields for each product',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView(workbookOnly: true)),
    ));

    Future<void> choose(String product) async {
      await tester.tap(find.text(product).last);
      await tester.pumpAndSettle();
    }

    await choose('ناودانی');
    expect(find.text('وزن کل شاخه'), findsWidgets);
    expect(find.text('ارتفاع'), findsOneWidget);
    expect(find.textContaining('متر'), findsWidgets);

    await choose('نبشی');
    expect(find.text('نوع بال'), findsOneWidget);
    expect(find.text('طول یک بال'), findsOneWidget);

    await choose('وال‌پست');
    expect(find.text('جنس'), findsOneWidget);
    expect(find.text('جان'), findsOneWidget);
    expect(find.text('بال'), findsWidgets);
    expect(find.text('وزن کل'), findsOneWidget);
    final wallpostLength = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.labelText == 'طول دلخواه وال‌پست');
    final metre = find.byWidgetPredicate(
        (widget) => widget is DropdownButton<String> && widget.value == 'm');
    expect(metre, findsOneWidget);
    await tester.tap(metre);
    await tester.pumpAndSettle();
    await tester.tap(find.text('سانتی‌متر').last);
    await tester.pumpAndSettle();
    await tester.enterText(wallpostLength, '50');
    await tester.pumpAndSettle();
    expect(find.text('۱٫۷۶۵ کیلوگرم'), findsWidgets);

    await choose('پروفیل / قوطی');
    expect(find.text('ارتفاع'), findsOneWidget);
    expect(find.text('عرض'), findsOneWidget);
    expect(find.text('ضخامت'), findsOneWidget);
    expect(find.text('وزن کل شاخه'), findsOneWidget);

    await choose('سپری');
    expect(find.text('نوع لبه'), findsOneWidget);
    expect(find.text('شمارهٔ سپری'), findsOneWidget);
    expect(find.text('وزن شاخه'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('workbook-only beam keeps factory selection in Persian',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView(workbookOnly: true)),
    ));

    await tester.tap(find.text('تیرآهن').last);
    await tester.pumpAndSettle();
    expect(find.text('کارخانه'), findsWidgets);
    final factoryDropdown = find.byType(DropdownButtonFormField<String>).first;
    await tester.tap(factoryDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('فایکو').last);
    await tester.pumpAndSettle();
    expect(find.text('فایکو'), findsWidgets);
    expect(find.text('وزن کل شاخه'), findsOneWidget);
    expect(find.textContaining('market:'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('manual plate, manual triangular gusset and workbook stud exist',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QuickCalculatorView(workbookOnly: true)),
    ));

    await tester.tap(find.text('ورودی دستی'));
    await tester.pumpAndSettle();
    expect(find.text('عرض شیت'), findsOneWidget);
    expect(find.text('طول شیت'), findsOneWidget);
    expect(find.text('وزن این ردیف: ۳۱٫۴۰۰ کیلوگرم'), findsOneWidget);

    await tester.tap(find.text('لچکی مثلثی').last);
    await tester.pumpAndSettle();
    expect(find.text('عرض مستطیل مبنا'), findsOneWidget);
    expect(find.text('طول مستطیل مبنا'), findsOneWidget);
    expect(find.textContaining('بر ۲ تقسیم'), findsWidgets);
    expect(find.text('وزن این ردیف: ۷۸٫۵۰۰ کیلوگرم'), findsOneWidget);

    await tester.tap(find.text('گل‌میخ').last);
    await tester.pumpAndSettle();
    expect(find.text('قطر'), findsOneWidget);
    expect(find.text('طول'), findsOneWidget);
    expect(find.text('وزن کل هر عدد'), findsOneWidget);
    expect(find.textContaining('میلی‌متر'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
