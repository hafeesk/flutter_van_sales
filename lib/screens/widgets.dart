import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';

class Pill extends StatelessWidget {
  final String text;
  final Color fg, bg;
  const Pill(this.text, {super.key, required this.fg, required this.bg});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
      );
}

class Stat extends StatelessWidget {
  final String label, value, sub;
  const Stat(this.label, this.value, this.sub, {super.key});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        const SizedBox(height: 4),
        FittedBox(child: Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
        const SizedBox(height: 2),
        Text(sub, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
      ]);
}

class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final pending = s.queueLength;
    final (color, text) = s.syncing
        ? (Colors.amber, 'Syncing…')
        : s.syncError != null
            ? (Colors.orange, pending > 0 ? '$pending waiting · offline or error' : 'Last sync failed')
            : (const Color(0xFF34D399), pending > 0 ? '$pending waiting to sync' : 'Synced ${_ago(s.lastSync)}');
    return Row(children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Flexible(child: Text('$text · ${s.warehouse}', style: const TextStyle(fontSize: 12, color: Color(0xFFA7F3D0)), overflow: TextOverflow.ellipsis)),
    ]);
  }

  static String _ago(DateTime? t) {
    if (t == null) return 'never';
    final m = DateTime.now().difference(t).inMinutes;
    return m < 1 ? 'just now' : m < 60 ? '$m min ago' : '${m ~/ 60} h ago';
  }
}

/// Bottom sheet to search and pick a customer. Returns the customer name (ID).
Future<String?> pickCustomer(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _CustomerPicker(),
    );

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker();
  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = s.customers
        .where((c) => q.isEmpty || '${c['customer_name']} ${c['name']} ${c['mobile_no'] ?? ''}'.toLowerCase().contains(q.toLowerCase()))
        .toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search customer, ID or mobile'),
            onChanged: (v) => setState(() => q = v),
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final c = list[i];
              return ListTile(
                title: Text(c['customer_name'] ?? c['name']),
                subtitle: Text('Outstanding ${s.money(s.outstanding(c['name']))}'),
                onTap: () => Navigator.pop(context, c['name'] as String),
              );
            },
          ),
        ),
      ]),
    );
  }
}

void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), backgroundColor: error ? Theme.of(context).colorScheme.error : null));
}
