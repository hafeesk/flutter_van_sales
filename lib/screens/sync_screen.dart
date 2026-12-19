import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/local_store.dart';
import '../main.dart';
import '../state/app_state.dart';
import 'widgets.dart';

/// "Waiting to sync": everything saved on the phone that ERPNext hasn't got yet.
class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key});

  static (String, IconData) _label(AppState s, Map<String, dynamic> d) => switch (d['kind']) {
        'customer' => ('New customer · ${d['customer_name']}', Icons.person_add_alt_1),
        'invoice' => ('Sale · ${s.customerName(d['customer'])} · ${s.money(d['grand'] as num)}', Icons.receipt_long_outlined),
        'payment' => ('Payment · ${s.customerName(d['customer'])} · ${s.money(d['amount'] as num)}', Icons.payments_outlined),
        'return' => ('Return · ${s.customerName(d['customer'])} · ${s.money(d['grand'] as num)}', Icons.assignment_return_outlined),
        'damage' => ('Damaged stock · ${(d['lines'] as List).length} items', Icons.broken_image_outlined),
        'stock_count' => ('Stock count · ${(d['lines'] as List).length} items', Icons.fact_check_outlined),
        'reload' => ('Refill request · ${(d['lines'] as List).length} items', Icons.local_shipping_outlined),
        'open_shift' => ('Shift opened', Icons.play_circle_outline),
        'close_shift' => ('Shift closed', Icons.nightlight_outlined),
        'visit' => ('Visit · ${s.customerName(d['customer'])} · ${d['outcome']}', Icons.place_outlined),
        'gps' => ('Route · ${(d['points'] as List).length} GPS points', Icons.route_outlined),
        _ => (d['kind'].toString(), Icons.description_outlined),
      };

  static Future<void> _delete(BuildContext context, AppState s, Map<String, dynamic> d, String label, bool err) async {
    final linked = d['kind'] == 'invoice' &&
        s.pendingDocs.any((p) => p['kind'] == 'payment' && LocalStore.list(p['allocations']).any((a) => a['ref'] == 'local:${d['localId']}'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete before sync?'),
        content: Text([
          label,
          err ? 'ERPNext refused this.' : 'It has not been sent to ERPNext yet.',
          if (d['kind'] == 'invoice') 'The items go back to the van stock.',
          if (linked) 'The payment collected for it is deleted too.',
          'This can\'t be undone — make it again if needed.',
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 48), backgroundColor: AppColors.bad),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.discard(d['localId']);
    if (context.mounted) toast(context, 'Deleted');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final pending = s.pendingDocs..sort((a, b) => (a['created'] ?? '').toString().compareTo((b['created'] ?? '').toString()));
    final errors = pending.where((d) => d['status'] == 'error').length;
    final last = s.lastLive ?? s.lastSync;
    final (title, sub, kind) = pending.isEmpty
        ? ('Everything is in ERPNext', 'Nothing waiting on this phone', 'good')
        : errors > 0
            ? ('$errors refused by ERPNext', 'Fix or delete them below (bin) — the rest wait behind them', 'bad')
            : s.isLive
                ? ('Sending ${pending.length}…', 'Connected', 'warn')
                : ('${pending.length} waiting for signal', 'Saved safely on this phone — sent automatically when online', 'warn');

    return Scaffold(
      appBar: AppBar(title: const Text('Sync', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: RefreshIndicator(
        onRefresh: s.sync,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: switch (kind) { 'good' => AppColors.goodBg, 'bad' => AppColors.badBg, _ => AppColors.warnBg },
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(children: [
              Icon(
                switch (kind) { 'good' => Icons.cloud_done_outlined, 'bad' => Icons.error_outline, _ => Icons.cloud_upload_outlined },
                size: 36,
                color: switch (kind) { 'good' => AppColors.good, 'bad' => AppColors.bad, _ => AppColors.warn },
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  Text(sub, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 4),
                  Text(last == null ? 'Not synced yet' : 'Last contact with ERPNext: ${DateFormat('HH:mm').format(last)}',
                      style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: s.syncing ? null : s.sync,
            icon: s.syncing ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Icon(Icons.sync),
            label: Text(s.syncing ? 'Syncing…' : 'Sync now'),
          ),
          if (s.parkedForOthers > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                const Icon(Icons.person_outline),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('${s.parkedForOthers} unsent items belong to another driver. They are sent when that driver signs in on this phone.',
                      style: const TextStyle(fontSize: 13)),
                ),
                TextButton(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Delete the other driver\'s items?'),
                        content: const Text('They are not in ERPNext. Deleting loses them for good.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
                          FilledButton(
                            style: FilledButton.styleFrom(minimumSize: const Size(96, 48), backgroundColor: AppColors.bad),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) await s.clearParked();
                  },
                  child: const Text('Delete', style: TextStyle(color: AppColors.bad)),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          if (pending.isNotEmpty)
            const Text('WAITING, IN THE ORDER THEY WILL BE SENT',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted, letterSpacing: .5)),
          const SizedBox(height: 8),
          ...pending.map((d) {
            final (label, icon) = _label(s, d);
            final when = DateTime.tryParse((d['created'] ?? '').toString());
            final err = d['status'] == 'error';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: err ? Border.all(color: AppColors.bad, width: 2) : null),
                child: Row(children: [
                  Icon(icon, color: err ? AppColors.bad : AppColors.ink),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(err ? (d['error'] ?? 'Refused') : 'Saved ${when == null ? '' : DateFormat('d MMM, HH:mm').format(when)}',
                          maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: err ? AppColors.bad : AppColors.muted)),
                    ]),
                  ),
                  if (!err) const StatusChip('Waiting', 'warn'),
                  if (AppState.canDiscard(d))
                    IconButton(
                      tooltip: 'Delete before sync',
                      style: IconButton.styleFrom(foregroundColor: AppColors.bad, minimumSize: const Size(48, 48)),
                      onPressed: s.syncing
                          ? () => toast(context, 'Sending now — try again in a moment', error: true)
                          : () => _delete(context, s, d, label, err),
                      icon: const Icon(Icons.delete_outline),
                    ),
                ]),
              ),
            );
          }),
        ]),
      ),
    );
  }
}
