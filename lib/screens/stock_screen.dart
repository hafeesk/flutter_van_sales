import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'widgets.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  String filter = 'all'; // all | low | sold

  Future<void> _reload(AppState s, List<Map<String, dynamic>> low) async {
    // default request: top each low item back up to 3× the low-stock threshold
    final lines = {for (final i in low) i['item_code'] as String: (s.lowStockAt * 3 - s.onVan(i['item_code'])).ceilToDouble()};
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Request reload'),
        content: Text('Creates a Material Request to transfer ${lines.length} low items to ${s.warehouse}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Request')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await s.requestReload(lines);
      if (mounted) toast(context, 'Reload request queued');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final stocked = s.items.where((i) => s.onVan(i['item_code']) > 0 || s.soldToday(i['item_code']) > 0).toList();
    final low = stocked.where((i) => s.onVan(i['item_code']) <= s.lowStockAt).toList();
    final shown = switch (filter) {
      'low' => low,
      'sold' => stocked.where((i) => s.soldToday(i['item_code']) > 0).toList(),
      _ => stocked,
    };
    final onVan = stocked.fold(0.0, (a, i) => a + s.onVan(i['item_code']));
    final sold = stocked.fold(0.0, (a, i) => a + s.soldToday(i['item_code']));

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Van stock', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text('Warehouse ${s.warehouse}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      body: RefreshIndicator(
        onRefresh: s.sync,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (low.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.warning_amber_rounded, color: AppColors.warn, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${low.length} ${low.length == 1 ? 'item is' : 'items are'} running low',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF78350F))),
                        Text(low.take(3).map((i) => i['item_name']).join(', ') + (low.length > 3 ? '…' : ''),
                            style: const TextStyle(fontSize: 14, color: Color(0xFF92400E))),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.warn, minimumSize: const Size.fromHeight(56)),
                    onPressed: () => _reload(s, low),
                    child: const Text('Ask depot to refill'),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
            ],
            Row(children: [
              Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Stat('Sold today', sold.toStringAsFixed(0), 'units')))),
              const SizedBox(width: 8),
              Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Stat('On van', onVan.toStringAsFixed(0), 'units')))),
              const SizedBox(width: 8),
              Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Stat('Low stock', '${low.length}', 'items')))),
            ]),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'all', label: Text('All items')),
                ButtonSegment(value: 'low', label: Text('Low stock')),
                ButtonSegment(value: 'sold', label: Text('Sold today')),
              ],
              selected: {filter},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => filter = v.first),
            ),
            const SizedBox(height: 12),
            if (shown.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Nothing here', style: TextStyle(color: AppColors.muted)))),
            Card(
              child: Column(
                children: shown.map((i) {
                  final qty = s.onVan(i['item_code']);
                  final sold = s.soldToday(i['item_code']);
                  final isLow = qty <= s.lowStockAt;
                  final start = qty + sold;
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(i['item_name'], style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                        Text(qty.toStringAsFixed(0), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: isLow ? AppColors.warn : AppColors.ink)),
                      ]),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: start <= 0 ? 0 : (qty / start).clamp(0, 1),
                          minHeight: 6,
                          backgroundColor: const Color(0xFFF3F4F6),
                          color: isLow ? const Color(0xFFEA580C) : AppColors.accent,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text('${i['item_code']} · sold today ${sold.toStringAsFixed(0)} ${i['uom'] ?? ''}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                    ]),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
