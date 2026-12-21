import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'car_wash.dart';
import 'collect_screen.dart';
import 'date_reports_screen.dart';
import 'einvoice_screen.dart';
import 'stock_ops_screens.dart';
import 'invoices_screen.dart';
import 'location_screen.dart';
import 'printer_screen.dart';
import 'reports_screen.dart';
import 'route_map_screen.dart';
import '../services/tracker.dart';
import 'sale_flow.dart';
import 'shift_screens.dart';
import 'stock_screen.dart';
import 'sync_screen.dart';
import 'print_preview.dart';
import 'widgets.dart';

/// Friendly home: blue hero header (sales today, shops ring, status chips)
/// and four big tiles.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _menu(BuildContext context, AppState s, String v) async {
    switch (v) {
      case 'drafts':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const InvoicesScreen(initialFilter: 'drafts')));
      case 'invoices':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const InvoicesScreen()));
      case 'route':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const RouteScreen()));
      case 'printer':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterScreen()));
      case 'einv':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const EinvoiceScreen()));
      case 'return':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const SalesReturnScreen()));
      case 'damage':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const DamagedStockScreen()));
      case 'count':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const StockCountScreen()));
      case 'opening':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const OpeningEntryScreen()));
      case 'closing':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const CloseShiftScreen()));
      case 'r_sales':
      case 'r_stock':
      case 'r_collection':
        final r = {'r_sales': RangeReport.sales, 'r_stock': RangeReport.stock}[v] ?? RangeReport.collection;
        Navigator.push(context, MaterialPageRoute(builder: (_) => RangeReportScreen(report: r)));
      case 'reprint':
      case 'reprint_dn':
        final last = s.lastInvoice;
        if (last == null) {
          toast(context, 'No invoice to reprint yet');
          return;
        }
        try {
          final ok = await printWithPreview(context, invoiceDocs(s, last, what: v == 'reprint_dn' ? 'delivery' : 'invoice'), copies: 1);
          if (ok && context.mounted) toast(context, 'Reprinted ${s.customerName(last['customer'])}');
        } catch (e) {
          if (context.mounted) toast(context, e.toString(), error: true);
        }
      case 'out':
        await confirmSignOut(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final invoicesToday = s.todayDocs.where((d) => d['kind'] == 'invoice' && AppState.isSale(d)).length;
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
          // ---------- hero header ----------
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1E3A8A), Color(0xFF2563EB), Color(0xFF3B82F6)],
                stops: [0, .6, 1],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              Positioned(right: -60, top: -60, child: _circle(220, .08)),
              Positioned(right: 40, top: 70 + MediaQuery.paddingOf(context).top, child: _circle(120, .06)),
              Padding(
                padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 14, 8, 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: Colors.white,
                      child: Text(_initials(s.user), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF1D4ED8))),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(DateFormat('EEEE d MMMM').format(DateTime.now()), style: const TextStyle(fontSize: 13, color: Colors.white70)),
                        Text('$hello, ${s.user.split(' ').first}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
                      ]),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'More',
                      icon: const Icon(Icons.more_vert, color: Colors.white),
                      onSelected: (v) => _menu(context, s, v),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'return', child: Text('Sales return')),
                        PopupMenuItem(value: 'damage', child: Text('Damaged stock')),
                        PopupMenuItem(value: 'count', child: Text('Stock count (end of day)')),
                        PopupMenuDivider(),
                        PopupMenuItem(value: 'opening', child: Text('Opening entry')),
                        PopupMenuItem(value: 'closing', child: Text('Closing entry (End my day)')),
                        PopupMenuDivider(),
                        PopupMenuItem(value: 'r_sales', child: Text('Daily sales report')),
                        PopupMenuItem(value: 'r_stock', child: Text('Stock sales report')),
                        PopupMenuItem(value: 'r_collection', child: Text('Payment collection report')),
                        PopupMenuDivider(),
                        PopupMenuItem(value: 'invoices', child: Text('Invoices')),
                        PopupMenuItem(value: 'einv', child: Text('E-invoices (UAE)')),
                        PopupMenuItem(value: 'drafts', child: Text('Draft invoices')),
                        PopupMenuItem(value: 'route', child: Text('Full route list')),
                        PopupMenuItem(value: 'reprint', child: Text('Reprint last invoice')),
                        PopupMenuItem(value: 'reprint_dn', child: Text('Reprint last delivery note')),
                        PopupMenuItem(value: 'printer', child: Text('Printer')),
                        PopupMenuItem(value: 'out', child: Text('Sign out')),
                      ],
                    ),
                  ]),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('Sold today', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white70)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text.rich(TextSpan(children: [
                              TextSpan(text: s.money(s.salesToday), style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
                              TextSpan(text: '  ${s.currency}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white70)),
                            ]), style: const TextStyle(color: Colors.white)),
                          ),
                          Text(
                            '${s.profile['name'] ?? s.posProfile}${s.territory.isEmpty ? '' : ' · ${s.territory}'}'
                            '${start == null ? '' : ' · since ${DateFormat('HH:mm').format(start)}'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFFBBF7D0)),
                          ),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 76,
                        height: 76,
                        child: Stack(alignment: Alignment.center, children: [
                          SizedBox(
                            width: 68,
                            height: 68,
                            child: CircularProgressIndicator(
                              value: total == 0 ? 0 : visited / total,
                              strokeWidth: 8,
                              strokeCap: StrokeCap.round,
                              color: Colors.white,
                              backgroundColor: Colors.white24,
                            ),
                          ),
                          Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('$visited/$total', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
                            const Text('shops', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white70)),
                          ]),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    _chip('Collected ${s.money(s.collectedToday)}', null, null),
                    _chip(syncText, syncKind == 'good' ? const Color(0xFF4ADE80) : syncKind == 'bad' ? const Color(0xFFF87171) : const Color(0xFFFBBF24),
                        () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()))),
                    _chip(Tracker.running ? 'GPS on' : 'GPS off', null,
                        () => Navigator.push(context, MaterialPageRoute(builder: (_) => Tracker.running ? const RouteMapScreen() : const LocationScreen()))),
                  ]),
                ]),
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
              const LicenseBanner(),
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
              Row(children: [
                const Expanded(child: Text('Quick actions', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                Text('${s.profile['name'] ?? s.posProfile}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              ]),
              const SizedBox(height: 10),
              // ---------- tiles ----------
              GridView.count(
                crossAxisCount: MediaQuery.sizeOf(context).width > 700 ? 3 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.4,
                children: s.isCarWash
                    ? [
                        _Tile(Icons.local_car_wash_outlined, 'New wash', s.walkinCustomer.isEmpty ? 'Pick customer' : 'Walk-in · cash', const [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                            () => startWash(context)),
                        _Tile(Icons.person_outline, 'Account customer', 'Fleet / company', const [Color(0xFF0891B2), Color(0xFF0E7490)], () => startSale(context)),
                        _Tile(Icons.search, 'Find vehicle', 'Plate history', const [Color(0xFFD97706), Color(0xFFB45309)],
                            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FindVehicleScreen()))),
                        _Tile(Icons.payments_outlined, 'Collection', 'Take a payment', const [Color(0xFF059669), Color(0xFF047857)],
                            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CollectScreen()))),
                        _Tile(Icons.bar_chart_rounded, 'My reports', '$invoicesToday washes today', const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
                            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyReportsScreen()))),
                        _Tile(Icons.nightlight_outlined, 'End my day', 'Close shift', const [Color(0xFF334155), Color(0xFF1E293B)],
                            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CloseShiftScreen()))),
                      ]
                    : [
                  _Tile(Icons.shopping_cart_outlined, 'New sale', 'Pick a shop', const [Color(0xFF2563EB), Color(0xFF1D4ED8)], () => startSale(context)),
                  _Tile(Icons.payments_outlined, 'Collection', 'Take a payment', const [Color(0xFF059669), Color(0xFF047857)],
                      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CollectScreen()))),
                  _Tile(Icons.inventory_2_outlined, 'Van stock', lowCount > 0 ? '$lowCount running low' : 'All good', const [Color(0xFFD97706), Color(0xFFB45309)],
                      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StockScreen()))),
                  _Tile(Icons.bar_chart_rounded, 'My reports', '$invoicesToday invoices today', const [Color(0xFF7C3AED), Color(0xFF6D28D9)],
                      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyReportsScreen()))),
                  _Tile(Icons.map_outlined, 'Route map', '$visited of $total shops', const [Color(0xFF0891B2), Color(0xFF0E7490)],
                      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RouteMapScreen()))),
                  _Tile(Icons.nightlight_outlined, 'End my day', 'Close shift', const [Color(0xFF334155), Color(0xFF1E293B)],
                      () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CloseShiftScreen()))),
                ],
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  static Future<void> noSale(BuildContext context, AppState s, Map<String, dynamic> customer) async {
    const reasons = ['Shop closed', 'Owner not there', 'No order today', 'Has enough stock', 'Will come later', 'Other'];
    String? picked = reasons.first;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('No sale at ${customer['customer_name'] ?? customer['name']}?', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(Tracker.running ? 'Pick a reason. Your location is saved with the visit.' : 'Pick a reason. The visit is saved.',
                  style: const TextStyle(fontSize: 14, color: AppColors.muted)),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 3,
                children: reasons
                    .map((r) => OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 52),
                            backgroundColor: picked == r ? AppColors.accentBg : Colors.white,
                            foregroundColor: picked == r ? const Color(0xFF1D4ED8) : AppColors.ink,
                            side: BorderSide(color: picked == r ? AppColors.accent : AppColors.line, width: picked == r ? 3 : 2),
                          ),
                          onPressed: () => setSheet(() => picked = r),
                          child: Text(r, style: const TextStyle(fontSize: 14)),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.ink),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save visit & go to next stop'),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ]),
          ),
        ),
      ),
    );
    if (ok == true && picked != null) {
      await s.noSale(customer['name'], picked!);
      if (context.mounted) toast(context, 'Visit saved');
    }
  }

}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label, hint;
  final List<Color> colors;
  final VoidCallback onTap;
  const _Tile(this.icon, this.label, this.hint, this.colors, this.onTap);
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1)),
            BoxShadow(color: Color(0x0D0F172A), blurRadius: 16, offset: Offset(0, 6)),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [BoxShadow(color: colors.first.withValues(alpha: .33), blurRadius: 14, offset: const Offset(0, 6))],
                  ),
                  child: Icon(icon, color: Colors.white),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                ]),
              ]),
            ),
          ),
        ),
      );
}

Widget _circle(double size, double opacity) => IgnorePointer(
      child: Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: opacity))),
    );

Widget _chip(String text, Color? dot, VoidCallback? onTap) => Material(
      color: Colors.white.withValues(alpha: .16),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (dot != null) ...[
              Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 5),
            ],
            Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
          ]),
        ),
      ),
    );

String _initials(String name) {
  final parts = name.replaceAll(RegExp(r'@.*'), '').split(RegExp(r'[\s._-]+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts[1][0] : '')).toUpperCase();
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
              subtitle: Text((c['mobile_no'] ?? '').toString()),
              trailing: StatusChip(st.label, st.kind),
              onTap: () => startSale(context, customer: c['name']),
              onLongPress: done ? null : () => HomeScreen.noSale(context, s, c),
            ),
          );
        },
      ),
    );
  }
}
