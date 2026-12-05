import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../services/printer.dart';
import '../state/app_state.dart';
import 'collect_screen.dart';
import 'invoices_screen.dart';
import 'printer_screen.dart';
import 'sale_flow.dart';
import 'shift_screens.dart';
import 'stock_screen.dart';
import 'sync_screen.dart';
import 'widgets.dart';

/// Friendly home: next stop with one big "Start sale", today's progress,
/// and four big tiles.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _menu(BuildContext context, AppState s, String v) async {
    switch (v) {
      case 'invoices':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const InvoicesScreen()));
      case 'route':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const RouteScreen()));
      case 'printer':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterScreen()));
      case 'reprint':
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
      case 'out':
        try {
          await s.signOut();
        } catch (e) {
          if (context.mounted) toast(context, e.toString(), error: true);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final next = s.nextStop;
    final total = s.customers.length;
    final visited = s.visitedCount;
    final lowCount = s.items.where((i) => s.onVan(i['item_code']) > 0 && s.onVan(i['item_code']) <= s.lowStockAt).length;
    final errors = s.pendingDocs.where((d) => d['status'] == 'error').toList();
    final start = DateTime.tryParse((s.shift?['start'] ?? '').toString());
    final hour = DateTime.now().hour;
    final hello = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';

    final (syncText, syncKind) = s.syncing
        ? ('Saving…', 'neutral')
        : errors.isNotEmpty
            ? ('${errors.length} need attention', 'bad')
            : s.queueLength > 0
                ? ('${s.queueLength} waiting for signal', 'warn')
                : s.isLive
                    ? ('Live · all saved', 'good')
                    : ('All saved · offline', 'neutral');

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: s.sync,
        child: ListView(padding: EdgeInsets.zero, children: [
          // ---------- greeting ----------
          Container(
            color: Colors.white,
            padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 12, 8, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(DateFormat('EEEE d MMMM').format(DateTime.now()), style: const TextStyle(fontSize: 14, color: AppColors.muted))),
                InkWell(borderRadius: BorderRadius.circular(999), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen())), child: StatusChip(syncText, syncKind)),
                PopupMenuButton<String>(
                  tooltip: 'More',
                  onSelected: (v) => _menu(context, s, v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'invoices', child: Text('Invoices')),
                    PopupMenuItem(value: 'route', child: Text('Full route list')),
                    PopupMenuItem(value: 'reprint', child: Text('Reprint last invoice')),
                    PopupMenuItem(value: 'printer', child: Text('Printer')),
                    PopupMenuItem(value: 'out', child: Text('Sign out')),
                  ],
                ),
              ]),
              const SizedBox(height: 4),
              Text('$hello, ${s.user.split(' ').first}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
              const SizedBox(height: 4),
              Text(
                '${s.profile['name'] ?? s.posProfile}${s.territory.isEmpty ? '' : ' · ${s.territory} route'}'
                '${start == null ? '' : ' · shift open since ${DateFormat('HH:mm').format(start)}'}',
                style: const TextStyle(fontSize: 14, color: AppColors.muted),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // ---------- problems first ----------
              ...errors.map((d) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: AppColors.badBg, borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        const Icon(Icons.error_outline, color: AppColors.bad),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('ERPNext refused a ${d['kind']} for ${s.customerName(d['customer'])}',
                                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.bad)),
                            Text(d['error'] ?? '', maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                          ]),
                        ),
                        TextButton(onPressed: () => s.discard(d['localId']), child: const Text('Remove')),
                      ]),
                    ),
                  )),
              // ---------- changes made in ERPNext ----------
              if (s.unseenNotices > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Material(
                    color: AppColors.accentBg,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InvoicesScreen(initialFilter: 'changed'))),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(children: [
                          const Icon(Icons.sync_alt, color: AppColors.accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${s.unseenNotices} invoice ${s.unseenNotices == 1 ? 'update' : 'updates'} from ERPNext',
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8))),
                              Text(s.notices.last['text'], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                            ]),
                          ),
                          const Icon(Icons.chevron_right, color: AppColors.accent),
                        ]),
                      ),
                    ),
                  ),
                ),
              // ---------- next stop ----------
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(20)),
                child: next == null
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('ROUTE DONE', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, letterSpacing: .6, fontSize: 13)),
                        const SizedBox(height: 6),
                        const Text('Every shop is visited 🎉', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 12),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF1D4ED8)),
                          onPressed: () => startSale(context),
                          child: const Text('Sell to another customer'),
                        ),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('NEXT STOP · ${visited + 1} OF $total',
                            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, letterSpacing: .6, fontSize: 13)),
                        const SizedBox(height: 6),
                        Text(next['customer_name'] ?? next['name'], style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          s.outstanding(next['name']) > 0 ? 'Owes ${s.money(s.outstanding(next['name']))} ${s.currency}' : (next['mobile_no'] ?? 'Nothing owed'),
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                        ),
                        const SizedBox(height: 14),
                        Row(children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF1D4ED8)),
                              onPressed: () => startSale(context, customer: next['name']),
                              icon: const Icon(Icons.shopping_cart_outlined),
                              label: const Text('Start sale'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 72,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white54, width: 2),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () => s.skip(next['name']),
                              child: const Text('Skip', style: TextStyle(fontSize: 14)),
                            ),
                          ),
                        ]),
                      ]),
              ),
              const SizedBox(height: 12),
              // ---------- today ----------
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Expanded(child: Text('Today', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                    Text('$visited of $total shops visited', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  ]),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : visited / total,
                      minHeight: 10,
                      backgroundColor: const Color(0xFFE2E8F0),
                      color: const Color(0xFF10B981),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: _bigNumber('Sold', s.money(s.salesToday))),
                    Expanded(child: _bigNumber('Money collected', s.money(s.collectedToday))),
                  ]),
                ]),
              ),
              const SizedBox(height: 12),
              // ---------- tiles ----------
              GridView.count(
                crossAxisCount: MediaQuery.of(context).size.width > 700 ? 4 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.45,
                children: [
                  _Tile(Icons.shopping_cart_outlined, 'New sale', const Color(0xFF1D4ED8), const Color(0xFFDBEAFE), () => startSale(context)),
                  _Tile(Icons.payments_outlined, 'Collect money', AppColors.good, AppColors.goodBg,
                      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CollectScreen()))),
                  _Tile(Icons.inventory_2_outlined, 'Van stock', AppColors.warn, AppColors.warnBg,
                      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StockScreen())),
                      badge: lowCount > 0 ? '$lowCount low' : null),
                  _Tile(Icons.nightlight_outlined, 'End my day', const Color(0xFF334155), const Color(0xFFF1F5F9),
                      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CloseShiftScreen()))),
                ],
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _bigNumber(String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        FittedBox(child: Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
      ]);
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color fg, bg;
  final VoidCallback onTap;
  final String? badge;
  const _Tile(this.icon, this.label, this.fg, this.bg, this.onTap, {this.badge});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: fg),
              ),
              Row(children: [
                Flexible(child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                if (badge != null) ...[const SizedBox(width: 6), StatusChip(badge!, 'warn')],
              ]),
            ]),
          ),
        ),
      );
}

/// Whole route as a simple list (menu › Full route list).
class RouteScreen extends StatelessWidget {
  const RouteScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text("Today's route")),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: s.customers.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          final c = s.customers[i];
          final done = s.visitedToday(c['name']);
          final st = done ? (label: 'Done', kind: 'good') : s.customerStatus(c['name']);
          return Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              leading: CircleAvatar(
                backgroundColor: done ? AppColors.goodBg : const Color(0xFFF1F5F9),
                child: Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w800, color: done ? AppColors.good : AppColors.ink)),
              ),
              title: Text(c['customer_name'] ?? c['name'], style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(s.outstanding(c['name']) > 0 ? 'Owes ${s.money(s.outstanding(c['name']))}' : (c['mobile_no'] ?? '')),
              trailing: StatusChip(st.label, st.kind),
              onTap: () => startSale(context, customer: c['name']),
            ),
          );
        },
      ),
    );
  }
}
