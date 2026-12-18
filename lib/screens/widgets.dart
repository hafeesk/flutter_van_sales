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
        .where((c) => q.isEmpty || searchMatch('${c['customer_name']} ${c['name']} ${c['mobile_no'] ?? ''} ${c['tax_id'] ?? ''}', q))
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Customer name, code or mobile'),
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

/// "1 Customer · 2 Items · 3 Review · 4 Pay" progress header used in the sale flow.
class StepHeader extends StatelessWidget {
  final int current; // 1..4
  const StepHeader(this.current, {super.key});
  static const _names = ['Customer', 'Items', 'Review', 'Pay'];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Semantics(
        label: 'Step $current of 4',
        child: Row(
          children: List.generate(4, (i) {
            final n = i + 1;
            final done = n < current, on = n == current;
            final bg = done ? AppColors.good : on ? AppColors.accent : const Color(0xFFE2E8F0);
            return Expanded(
              child: Column(children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: bg,
                  child: Text(done ? '✓' : '$n',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: done || on ? Colors.white : AppColors.muted)),
                ),
                const SizedBox(height: 4),
                Text(_names[i],
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: done ? AppColors.good : on ? AppColors.ink : AppColors.muted)),
              ]),
            );
          }),
        ),
      ),
    );
  }
}

/// Coloured status chip: kind = good | warn | bad | neutral.
class StatusChip extends StatelessWidget {
  final String text, kind;
  const StatusChip(this.text, this.kind, {super.key});
  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (kind) {
      'good' => (AppColors.good, AppColors.goodBg),
      'warn' => (AppColors.warn, AppColors.warnBg),
      'bad' => (AppColors.bad, AppColors.badBg),
      _ => (const Color(0xFF334155), const Color(0xFFE2E8F0)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
    );
  }
}

/// White panel with the sticky primary actions at the bottom of a screen.
class BottomActions extends StatelessWidget {
  final List<Widget> children;
  const BottomActions({super.key, required this.children});
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x140F172A), blurRadius: 20, offset: Offset(0, -6))]),
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

/// Sign out from anywhere. With unsent items the driver chooses: keep them on
/// the phone (sent when they sign in again) or delete them.
Future<void> confirmSignOut(BuildContext context) async {
  final s = context.read<AppState>();
  final pending = s.queueLength;
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Sign out?'),
      content: Text(pending == 0
          ? 'Everything is saved in ERPNext.${s.hasShift ? '\n\nYour shift stays open — close it after you sign in again.' : ''}'
          : '$pending ${pending == 1 ? 'item is' : 'items are'} not sent to ERPNext yet.\n\n'
              'Keep them on this phone and they are sent automatically the next time you sign in here. '
              'Another driver signing in will not send them.${s.hasShift ? '\n\nYour shift stays open.' : ''}'),
      actionsOverflowDirection: VerticalDirection.down,
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        if (pending > 0)
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: const Text('Delete them & sign out', style: TextStyle(color: AppColors.bad)),
          ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
          onPressed: () => Navigator.pop(ctx, 'keep'),
          child: Text(pending > 0 ? 'Keep & sign out' : 'Sign out'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'discard') {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete unsent items?'),
        content: Text('$pending sales, payments or visits that are not in ERPNext will be lost. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep them')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 48), backgroundColor: AppColors.bad),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true) return;
  }
  await s.signOut(discard: choice == 'discard');
}


/// Stops new sales / collections when the licence is not valid.
/// Returns true when the action may go ahead.
bool licenseAllows(BuildContext context) {
  final s = context.read<AppState>();
  if (!s.licenseReadOnly) return true;
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.lock_outline, color: AppColors.bad, size: 36),
      title: const Text('Licence not valid'),
      content: Text('${s.licenseMessage.isEmpty ? 'The Van Sales licence is not valid.' : s.licenseMessage}\n\n'
          'Sales already saved on this phone are still sent to ERPNext. Contact your app provider to renew.'),
      actions: [FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );
  return false;
}

/// Home banner: licence ending soon (amber) or not valid (red).
class LicenseBanner extends StatelessWidget {
  const LicenseBanner({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.licenseWarn) return const SizedBox.shrink();
    final bad = s.licenseReadOnly;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: bad ? AppColors.badBg : AppColors.warnBg, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Icon(bad ? Icons.lock_outline : Icons.schedule, color: bad ? AppColors.bad : AppColors.warn),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(bad ? 'Licence not valid — new sales are stopped' : 'Licence ending soon',
                  style: TextStyle(fontWeight: FontWeight.w700, color: bad ? AppColors.bad : AppColors.ink)),
              if (s.licenseMessage.isNotEmpty) Text(s.licenseMessage, style: const TextStyle(fontSize: 13)),
            ]),
          ),
        ]),
      ),
    );
  }
}


/// Search helper: every word typed must appear somewhere (any order, any case),
/// so "rice 5" finds "Basmati Rice 5kg" and "CUST-0012" finds by code.
bool searchMatch(String haystack, String query) {
  final h = haystack.toLowerCase();
  return query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(h.contains);
}


/// ERPNext document number of a document made on this phone, live: shows
/// "Getting number from ERPNext…" until the sync gives it a name.
class ErpNumber extends StatelessWidget {
  final String localId;
  final String label;
  const ErpNumber(this.localId, {super.key, this.label = 'Invoice no'});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final d = s.localDoc(localId);
    final name = (d?['name'] ?? '').toString();
    final err = d?['status'] == 'error';
    final (text, fg, bg, icon) = name.isNotEmpty
        ? ('$label: $name', AppColors.good, AppColors.goodBg, Icons.tag)
        : err
            ? ('Not in ERPNext — refused, see Sync', AppColors.bad, AppColors.badBg, Icons.error_outline)
            : s.syncing
                ? ('Getting $label from ERPNext…', AppColors.accent, AppColors.accentBg, Icons.sync)
                : ('$label: waiting for signal', AppColors.warn, AppColors.warnBg, Icons.cloud_off);
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 6),
          Flexible(child: SelectableText(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg))),
        ]),
      ),
    );
  }
}
