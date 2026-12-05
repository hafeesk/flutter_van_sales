import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'collect_screen.dart';
import 'invoice_screen.dart';
import 'route_map_screen.dart';
import 'widgets.dart';

/// The driver's own numbers: today / this week / this month.
class MyReportsScreen extends StatefulWidget {
  const MyReportsScreen({super.key});
  @override
  State<MyReportsScreen> createState() => _MyReportsScreenState();
}

class _MyReportsScreenState extends State<MyReportsScreen> {
  String period = 'week';
  late Future<Map<String, dynamic>> _data;

  @override
  void initState() {
    super.initState();
    _data = context.read<AppState>().myReport(period);
  }

  void _load(String p) => setState(() {
        period = p;
        _data = context.read<AppState>().myReport(p);
      });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('My reports', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: RefreshIndicator(
        onRefresh: () async => _load(period),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'today', label: Text('Today')),
              ButtonSegment(value: 'week', label: Text('This week')),
              ButtonSegment(value: 'month', label: Text('This month')),
            ],
            selected: {period},
            onSelectionChanged: (v) => _load(v.first),
          ),
          const SizedBox(height: 12),
          FutureBuilder<Map<String, dynamic>>(
            future: _data,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
              }
              if (snap.hasError) {
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(16)),
                  child: const Text('No signal. Week and month reports come from ERPNext — Today works offline.',
                      style: TextStyle(color: Color(0xFF78350F), fontWeight: FontWeight.w600)),
                );
              }
              final r = snap.data!;
              final change = r['sold_change'] as num?;
              final days = (r['by_day'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
              final best = (r['best_sellers'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
              final sold = (r['sold'] as num).toDouble();
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (r['online'] != true)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('Offline — today\'s numbers from this phone', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.7,
                  children: [
                    _kpi('Sold', s.money(sold),
                        change == null ? '${r['invoices']} invoices' : '${change >= 0 ? '▲' : '▼'} ${change.abs().toStringAsFixed(0)}% vs before',
                        change == null ? AppColors.muted : change >= 0 ? AppColors.good : AppColors.bad),
                    _kpi('Collected', s.money(r['collected'] as num),
                        sold > 0 ? '${((r['collected'] as num) / sold * 100).clamp(0, 999).toStringAsFixed(0)}% of sales' : '', AppColors.muted),
                    _kpi('Credit given', s.money(r['credit_given'] as num), '${r['on_account']} invoices on account', AppColors.muted),
                    _kpi('Shops visited', '${r['shops_visited']}', '${r['no_sale_visits']} no-sale visits', AppColors.muted),
                  ],
                ),
                const SizedBox(height: 12),
                if (days.length > 1) _Bars(days: days, money: s.money),
                if (days.length > 1) const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Best sellers', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    if (best.isEmpty) const Text('No sales yet', style: TextStyle(color: AppColors.muted)),
                    ...best.map((b) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            ItemPicture(item: s.item(b['item_code'].toString()) ?? b, width: 40, height: 40, radius: BorderRadius.circular(10)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(b['item_name'] ?? b['item_code'], style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text('${(b['qty'] as num).toStringAsFixed(0)} sold', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                              ]),
                            ),
                            Text(s.money(b['amount'] as num), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                          ]),
                        )),
                  ]),
                ),
              ]);
            },
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _link('Who owes me', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BalancesScreen())))),
            const SizedBox(width: 10),
            Expanded(child: _link('Visits & map', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RouteMapScreen())))),
          ]),
        ]),
      ),
    );
  }

  Widget _kpi(String label, String value, String sub, Color subColor) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          FittedBox(child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: subColor)),
        ]),
      );

  Widget _link(String label, VoidCallback onTap) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
              const Icon(Icons.arrow_forward, color: AppColors.accent, size: 20),
            ]),
          ),
        ),
      );
}

/// Simple bar chart: sales per day, today highlighted.
class _Bars extends StatelessWidget {
  final List<Map<String, dynamic>> days;
  final String Function(num) money;
  const _Bars({required this.days, required this.money});

  @override
  Widget build(BuildContext context) {
    final max = days.fold<double>(0, (a, d) => (d['amount'] as num) > a ? (d['amount'] as num).toDouble() : a);
    final many = days.length > 10;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Sales by day', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        SizedBox(
          height: 140,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: days.asMap().entries.map((e) {
              final d = e.value;
              final v = (d['amount'] as num).toDouble();
              final last = e.key == days.length - 1;
              final date = DateTime.tryParse(d['date'].toString());
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: many ? 1 : 4),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (!many && v > 0)
                      FittedBox(child: Text(v.toStringAsFixed(0), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: last ? AppColors.accent : AppColors.muted))),
                    const SizedBox(height: 2),
                    Container(
                      height: max <= 0 ? 4 : (v / max * 96).clamp(4, 96),
                      decoration: BoxDecoration(
                        color: v == 0 ? const Color(0xFFE2E8F0) : last ? AppColors.accent : const Color(0xFF93C5FD),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(date == null ? '' : many ? DateFormat('d').format(date) : DateFormat('EEE').format(date),
                        style: TextStyle(fontSize: many ? 9 : 11, fontWeight: last ? FontWeight.w800 : FontWeight.w600)),
                  ]),
                ),
              );
            }).toList(),
          ),
        ),
      ]),
    );
  }
}

/// What my customers owe, by how late, most late first.
class BalancesScreen extends StatelessWidget {
  const BalancesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final b = s.balances();
    double part(double v) => b.total <= 0 ? 0 : v / b.total;
    return Scaffold(
      appBar: AppBar(title: const Text('Who owes me', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('My customers owe', style: TextStyle(fontSize: 13, color: Color(0xFFCBD5E1))),
            Text.rich(TextSpan(children: [
              TextSpan(text: s.money(b.total), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white)),
              TextSpan(text: ' ${s.currency}', style: const TextStyle(fontSize: 15, color: Color(0xFFCBD5E1))),
            ])),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 12,
                child: Row(children: [
                  Expanded(flex: (part(b.notDue) * 1000).round() + 1, child: Container(color: const Color(0xFF34D399))),
                  Expanded(flex: (part(b.late) * 1000).round() + 1, child: Container(color: const Color(0xFFFBBF24))),
                  Expanded(flex: (part(b.veryLate) * 1000).round() + 1, child: Container(color: const Color(0xFFF87171))),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _bucket('Not due yet', s.money(b.notDue), const Color(0xFFA7F3D0))),
              Expanded(child: _bucket('1–30 days late', s.money(b.late), const Color(0xFFFDE68A))),
              Expanded(child: _bucket('30+ days late', s.money(b.veryLate), const Color(0xFFFECACA))),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        const Text('MOST LATE FIRST', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted, letterSpacing: .5)),
        const SizedBox(height: 8),
        if (b.rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Nobody owes anything 🎉'))),
        ...b.rows.map((r) {
          final late = r['days_late'] as int;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.customerName(r['customer']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      StatusChip(late <= 0 ? 'Not due' : '$late days late', late <= 0 ? 'good' : late > 30 ? 'bad' : 'warn'),
                      Text('${r['invoices']} ${r['invoices'] == 1 ? 'invoice' : 'invoices'}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(s.money(r['amount'] as num), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  TextButton(
                    onPressed: () {
                      s.selectCustomer(r['customer']);
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const CollectScreen()));
                    },
                    child: const Text('Collect', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ]),
              ]),
            ),
          );
        }),
      ]),
    );
  }

  Widget _bucket(String label, String value, Color color) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
        Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
      ]);
}
