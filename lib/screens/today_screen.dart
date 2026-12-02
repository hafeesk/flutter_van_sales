import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import '../services/printer.dart';
import 'printer_screen.dart';
import 'shift_screens.dart';
import 'widgets.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final visited = s.customers.where((c) => s.visitedToday(c['name'])).length;
    final errors = s.pendingDocs.where((d) => d['status'] == 'error').toList();

    return RefreshIndicator(
      onRefresh: s.sync,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          // ---------- header ----------
          Container(
            color: AppColors.ink,
            padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 16, 20, 72),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${DateFormat('EEE, d MMM').format(DateTime.now())}${s.territory.isEmpty ? '' : ' · ${s.territory}'}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFFC7CDD6))),
                    const SizedBox(height: 2),
                    Text(s.user, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white), overflow: TextOverflow.ellipsis),
                    Text('Shift ${s.shift?['name'] ?? ''} · since ${(s.shift?['start'] ?? '').toString().split('.').first}', style: const TextStyle(fontSize: 11, color: Color(0xFFC7CDD6))),
                  ]),
                ),
                IconButton.filledTonal(
                  tooltip: 'Sync now',
                  onPressed: s.syncing ? null : s.sync,
                  icon: s.syncing ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync),
                ),
                PopupMenuButton<String>(
                  iconColor: Colors.white,
                  onSelected: (v) async {
                    if (v == 'close') {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const CloseShiftScreen()));
                      return;
                    }
                    if (v == 'printer') {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterScreen()));
                      return;
                    }
                    if (v == 'reprint') {
                      final last = s.lastInvoice;
                      if (last == null) {
                        toast(context, 'No invoice to reprint yet');
                        return;
                      }
                      try {
                        await PrinterService.printInvoice(s, last, copies: 1);
                        if (context.mounted) toast(context, 'Reprinted ${s.customerName(last['customer'])}');
                      } catch (e) {
                        if (context.mounted) toast(context, e.toString(), error: true);
                      }
                      return;
                    }
                    try {
                      await s.signOut();
                    } catch (e) {
                      if (context.mounted) toast(context, e.toString(), error: true);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'reprint', child: Text('Reprint last invoice')),
                    PopupMenuItem(value: 'printer', child: Text('Printer')),
                    PopupMenuItem(value: 'close', child: Text('Close shift')),
                    PopupMenuItem(value: 'out', child: Text('Sign out')),
                  ],
                ),
              ]),
              const SizedBox(height: 14),
              const SyncBadge(),
            ]),
          ),
          // ---------- KPIs ----------
          Transform.translate(
            offset: const Offset(0, -56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    Expanded(child: Stat('Sales today', s.money(s.salesToday), s.currency)),
                    Expanded(child: Stat('Collected', s.money(s.collectedToday), s.currency)),
                    Expanded(child: Stat('Visits', '$visited / ${s.customers.length}', 'customers')),
                  ]),
                ),
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // ---------- quick actions ----------
                Row(children: [
                  _Quick(Icons.receipt_long_outlined, 'New Invoice', () => s.setTab(1)),
                  _Quick(Icons.payments_outlined, 'Collect', () => s.setTab(3)),
                  _Quick(Icons.inventory_2_outlined, 'Van Stock', () => s.setTab(2)),
                ].expand((w) => [Expanded(child: w), const SizedBox(width: 8)]).toList()..removeLast()),
                // ---------- rejected docs ----------
                if (errors.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('Needs attention', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ...errors.map((d) => Card(
                        color: AppColors.warnBg,
                        child: ListTile(
                          title: Text('${d['kind']} · ${s.customerName(d['customer'])}'),
                          subtitle: Text(d['error'] ?? '', maxLines: 3, overflow: TextOverflow.ellipsis),
                          trailing: TextButton(
                            onPressed: () => s.discard(d['localId']),
                            child: const Text('Discard'),
                          ),
                        ),
                      )),
                ],
                // ---------- route ----------
                const SizedBox(height: 20),
                Row(children: [
                  const Expanded(child: Text("Today's route", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                  Text('${s.customers.length - visited} remaining', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
                const SizedBox(height: 8),
                ...s.customers.asMap().entries.map((e) {
                  final c = e.value;
                  final done = s.visitedToday(c['name']);
                  final due = s.outstanding(c['name']);
                  final overdue = s.openFor(c['name']).any((r) => (r['due_date'] ?? '').toString().compareTo(s.today) < 0);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        onTap: () {
                          s.selectCustomer(c['name']);
                          s.setTab(1);
                        },
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: done ? AppColors.goodBg : const Color(0xFFF3F4F6),
                          child: Text('${e.key + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: done ? AppColors.good : AppColors.ink)),
                        ),
                        title: Text(c['customer_name'] ?? c['name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(due > 0 ? 'Outstanding ${s.money(due)}' : (c['mobile_no'] ?? 'No balance')),
                        trailing: done
                            ? const Pill('Done', fg: AppColors.good, bg: AppColors.goodBg)
                            : overdue
                                ? const Pill('Overdue', fg: AppColors.warn, bg: AppColors.warnBg)
                                : const Pill('Pending', fg: AppColors.ink, bg: Color(0xFFF3F4F6)),
                      ),
                    ),
                  );
                }),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _Quick extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Quick(this.icon, this.label, this.onTap);
  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              Icon(icon, color: AppColors.accent),
              const SizedBox(height: 6),
              Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}
