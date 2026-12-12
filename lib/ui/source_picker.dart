import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';

import '../domain/product_text.dart';
import '../domain/source_browser.dart';
import 'common.dart';

/// Values can be a lazy projection of many thousands of quotes. Only open
/// pickers enumerate them, and only visible options get a widget. An empty
/// result clears a field, while dismissing the sheet makes no change.
Future<String?> pickSourceValue(BuildContext context,
        {required String title,
        required Iterable<String> values,
        String? selected,
        Map<String, String> names = const {},
        bool allowAll = true}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _Picker(
        title: title,
        values: values,
        selected: selected,
        names: names,
        allowAll: allowAll,
      ),
    );

class _Picker extends StatefulWidget {
  const _Picker(
      {required this.title,
      required this.values,
      required this.selected,
      required this.names,
      required this.allowAll});
  final String title;
  final Iterable<String> values;
  final String? selected;
  final Map<String, String> names;
  final bool allowAll;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  List<String>? _all;
  List<String>? _visible;
  Timer? _delay;
  int _run = 0;

  String _label(String id) => widget.names[id] ?? id;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    // Insert incrementally in display order rather than sorting e.g. 50,000
    // distinct product names in one synchronous call at the end of the scan.
    final unique = SplayTreeSet<String>((a, b) {
      final order = _label(a).compareTo(_label(b));
      return order != 0 ? order : a.compareTo(b);
    });
    if (!await visitSourceItems(widget.values, (value) {
      if (value.isNotEmpty) unique.add(value);
    }, () => !mounted)) return;
    final items = <String>[];
    if (!await visitSourceItems(unique, items.add, () => !mounted)) return;
    if (mounted) setState(() => _all = _visible = items);
  }

  void _search(String text) {
    _delay?.cancel();
    final run = ++_run;
    final query = ProductText.normalizeLower(text);
    setState(() => _visible = query.isEmpty ? _all : null);
    if (query.isEmpty) return;
    _delay = Timer(const Duration(milliseconds: 200), () async {
      final found = <String>[];
      final done = await visitSourceItems(_all!, (value) {
        if (ProductText.normalizeLower(_label(value)).contains(query)) {
          found.add(value);
        }
      }, () => !mounted || run != _run);
      if (done && mounted && run == _run) setState(() => _visible = found);
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = _visible;
    return SafeArea(
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: FractionallySizedBox(
          heightFactor: .85,
          child: Column(children: [
            ListTile(
              title: Text(widget.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: const CloseButton(),
            ),
            if ((_all?.length ?? 0) > 10)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: TextField(
                  key: const ValueKey('source-picker-search'),
                  decoration: const InputDecoration(
                    labelText: 'جست‌وجو در فهرست',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: _search,
                ),
              ),
            if (widget.allowAll)
              ListTile(
                title: const Text('همه'),
                selected: widget.selected == null,
                onTap: () => Navigator.pop(context, ''),
              ),
            Expanded(
              child: items == null
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                      ? const Center(
                          child: Text('موردی پیدا نشد.',
                              style: TextStyle(color: muted)))
                      : ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, i) {
                            final id = items[i];
                            return ListTile(
                              title: Text(_label(id),
                                  maxLines: 2, overflow: TextOverflow.ellipsis),
                              selected: id == widget.selected,
                              onTap: () => Navigator.pop(context, id),
                            );
                          },
                        ),
            ),
          ]),
        ),
      ),
    );
  }
}
