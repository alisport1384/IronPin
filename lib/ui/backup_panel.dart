import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/app_logger.dart';
import '../data/backup.dart';
import '../data/controller.dart';
import 'common.dart';

class BackupPanel extends StatefulWidget {
  final MarketController c;
  const BackupPanel({super.key, required this.c});
  @override
  State<BackupPanel> createState() => _BackupPanelState();
}

class _BackupPanelState extends State<BackupPanel> {
  String? status;
  bool working = false;
  Future<void> run(bool importing) async {
    final c = widget.c;
    if (working || c.busy || c.transferring) return;
    var restoreSettings = false;
    if (importing) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
              builder: (ctx, update) => AlertDialog(
                    title: const Text('بازیابی ادغامی بکاپ'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text(
                          'قیمت‌ها و تاریخچه بدون حذف داده‌های فعلی ادغام می‌شوند؛ تکراری‌ها دوباره ثبت نمی‌شوند. '
                          'قیمت جدیدتر مقدم است. پیش‌فرض، حفظ تنظیمات موجود و بازیابی تنظیمات غایب است؛ کانال‌ها ادغام می‌شوند. '
                          'برای بازیابی انتخاب‌های گوشی قبلی، گزینه زیر را روشن کنید. فایل نامعتبر هیچ تغییری ایجاد نمی‌کند.'),
                      CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: restoreSettings,
                          title: const Text(
                              'تنظیمات کاربری بکاپ، از جمله روشن/خاموش بودن منابع، جایگزین شوند. وضعیت هوش جستجوگر ۲ در هر حالت از فایل برمی‌گردد.',
                              style: TextStyle(fontSize: 12)),
                          onChanged: (v) =>
                              update(() => restoreSettings = v ?? false)),
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('انصراف')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('انتخاب فایل'))
                    ],
                  )));
      if (ok != true || !mounted || c.busy || c.transferring) return;
    }
    await c.pauseForTransfer();
    if (!mounted) {
      c.transferState(false);
      return;
    }
    setState(() {
      working = true;
      status = importing
          ? 'در حال انتخاب و بررسی بکاپ…'
          : 'در حال آماده‌سازی بکاپ کامل…';
    });
    try {
      final backup = MarketBackup(c.store);
      if (importing) {
        final result =
            await backup.importFromPicker(restoreSettings: restoreSettings);
        if (result != null) await c.imported();
        if (mounted) {
          setState(() => status = result == null
              ? 'بازیابی لغو شد؛ داده تغییری نکرد.'
              // The file says what it holds: a rowless export (a fresh
              // phone's) is named as such instead of reporting «۰ افزوده»
              // as if the restore had worked normally.
              : result.fileHasNoRows
                  ? 'این فایل اصلاً هیچ ردیف قیمتی ندارد؛ فقط تنظیماتش بازیابی شد. برای بازگشت قیمت‌ها فایلی را بگیرید که دست‌کم یک بار قیمت گرفته باشد.'
                  : (result.latest == 0 && result.history == 0)
                      ? 'فایل ردیف داشت ولی هیچ‌کدید افزوده نشد؛ همهٔ ردیف‌ها تکراری یا قدیمی‌تر از نسخه‌های همین دستگاه بودند. ${fmt(result.settings)} تنظیم و ${fmt(result.sync)} وضعیت منبع بازیابی شد.'
                      : 'ادغام انجام شد: ${fmt(result.latest)} قیمت افزوده/به‌روز، ${fmt(result.history)} ثبت تاریخی، '
                          '${fmt(result.settings)} تنظیم و ${fmt(result.sync)} وضعیت منبع. ${fmt(result.skipped)} رکورد تکراری/مقدم‌نبودن کنار گذاشته شد.');
        }
      } else {
        final destination = await backup.exportToPicker();
        if (mounted) {
          setState(() => status = destination == null
              ? 'خروجی لغو شد.'
              : 'بکاپ کامل در فایل انتخاب‌شده ذخیره شد.');
        }
      }
    } catch (e, stack) {
      AppLogger.instance.capture(e, stack, section: 'backup');
      if (mounted) {
        setState(() => status = e is FormatException
            ? e.message
            : e is PlatformException
                ? 'انتخاب یا خواندن/نوشتن فایل انجام نشد؛ فایل معتبر، فضای خالی و دسترسی پوشه را بررسی کنید.'
                : 'عملیات بکاپ انجام نشد؛ داده‌های قبلی حذف نمی‌شوند. فضای خالی و سلامت فایل را بررسی کنید.');
      }
    } finally {
      c.transferState(false);
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
          initiallyExpanded: true,
          tilePadding: EdgeInsets.zero,
          title: const Text('بکاپ کامل روی هارد و بازیابی بدون حذف'),
          children: [
            const Text(
                'بکاپ شامل همهٔ قیمت‌های جاری، تمام تاریخچه، منابع، تنظیمات و وضعیت‌های همگام‌سازی است. با «ذخیره روی هارد/USB» محل ذخیره را در پنجرهٔ فایل Android انتخاب کنید. '
                'بازیابی فقط ادغام می‌کند: قیمت‌ها و تاریخچهٔ فعلی پاک یا جایگزین نمی‌شوند؛ موارد تکراری کنار گذاشته می‌شوند و نسخهٔ جدیدتر مقدم است. '
                'تنظیمات فعلی نیز پیش‌فرض حفظ می‌شوند؛ در صورت انتخاب گزینهٔ بازیابی تنظیمات، فقط تنظیمات کاربری از بکاپ جایگزین می‌شود. '
                'فایل محلی ironpin.jsonl.gz (فشردهٔ gzip) است؛ فایل‌های ironpin.jsonl نسخهٔ قبلی هم بازیابی می‌شوند. بدون حساب یا ارسال به سرور. سقف کلی اندازه/تعداد ردیف ندارد، ولی هر رکورد حداکثر ۲ مگابایت است. بکاپ رمزگذاری‌شده نیست.',
                style: TextStyle(fontSize: 11, height: 1.9)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: working || widget.c.busy || widget.c.transferring
                    ? null
                    : () => run(false),
                icon: const Icon(Icons.save_alt),
                label: const Text('ذخیره بکاپ کامل روی هارد / USB')),
            OutlinedButton.icon(
                onPressed: working || widget.c.busy || widget.c.transferring
                    ? null
                    : () => run(true),
                icon: const Icon(Icons.restore),
                label: const Text('انتخاب فایل و بازیابی ادغامی')),
            if (working) const LinearProgressIndicator(),
            if (status != null)
              Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(status!,
                      style: const TextStyle(fontSize: 12, height: 1.8))),
          ]);
}
