import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'invoice_screen.dart';
import 'scanner_screen.dart';
import 'stock_ops_screens.dart';
import 'widgets.dart';

/// Small dialog buttons (the theme's buttons are full-width, which dialogs can't fit).
final _dialogBtn = FilledButton.styleFrom(minimumSize: const Size(96, 48));

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  String filter = 'all'; // all | low | sold
  final _search = TextEditingController();
  String q = '';

  Future<void> _reload(AppState s, Map<String, double> lines, String what) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Ask depot to refill'),
        content: Text('Creates a Material Request to send $what to ${s.warehouse}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(style: _dialogBtn, onPressed: () => Navigator.pop(context, true), child: const Text('Send request')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await s.requestReload(lines);
      if (mounted) toast(context, 'Request saved — it goes to the depot automatically');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _scan(AppState s) async {
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScannerScreen()));
    if (code == null || !mounted) return;
    final item = s.itemByBarcode(code);
    if (item == null) {
      toast(context, 'No item with barcode $code', error: true);
      return;
    }
    _details(context, s, s.item(item)!);
  }

  /// Item detail: van stock + live stock in every warehouse of the company.
  void _details(BuildContext context, AppState s, Map<String, dynamic> it) {
    final code = it['item_code'] as String;
    final qtyCtrl = TextEditingController(text: (s.lowStockAt * 3 - s.onVan(code)).clamp(1, 9999).ceil().toString());
    final live = s.itemStock(code);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Row(children: [
              ItemPicture(item: it, width: 64, height: 64, radius: BorderRadius.circular(14)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it['item_name'] ?? code, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  Text('$code · ${it['item_group'] ?? ''}', style: const TextStyle(color: AppColors.muted)),
                  Text('${s.money(s.priceOf(code))} ${s.currency} / ${it['uom'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
              ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: _box('In your van', s.onVan(code).toStringAsFixed(0), s.onVan(code) <= s.lowStockAt ? AppColors.warn : AppColors.ink)),
              const SizedBox(width: 10),
              Expanded(child: _box('Sold today', s.soldToday(code).toStringAsFixed(0), AppColors.ink)),
            ]),
            const SizedBox(height: 16),
            const Text('OTHER WAREHOUSES (LIVE)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted, letterSpacing: .5)),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: live,
              builder: (_, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                }
                if (snap.hasError) {
                  return Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(14)),
                    child: const Text('No signal — other warehouses show when you are online.', style: TextStyle(color: AppColors.muted)),
                  );
                }
                final rows = snap.data!.where((r) => r['is_van'] != true).toList();
                if (rows.isEmpty) {
                  return const Text('Not in stock in any other warehouse.', style: TextStyle(color: AppColors.muted));
                }
                return Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
                  child: Column(
                    children: rows
                        .map((r) => ListTile(
                              title: Text(r['warehouse'], style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: (r['reserved_qty'] as num? ?? 0) > 0 ? Text('${(r['reserved_qty'] as num).toStringAsFixed(0)} reserved') : null,
                              trailing: Text((r['actual_qty'] as num).toStringAsFixed(0),
                                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: (r['actual_qty'] as num) > 0 ? AppColors.ink : AppColors.muted)),
                            ))
                        .toList(),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            Row(children: [
              SizedBox(
                width: 110,
                child: TextField(
                  controller: qtyCtrl,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  decoration: const InputDecoration(labelText: 'Qty'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                    if (qty <= 0) return;
                    Navigator.pop(ctx);
                    _reload(s, {code: qty}, '${qty.toStringAsFixed(0)} × ${it['item_name']}');
                  },
                  child: const Text('Ask depot for this'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _box(String label, String value, Color color) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          Text(value, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final stocked = s.items.where((i) => s.onVan(i['item_code']) > 0 || s.soldToday(i['item_code']) > 0).toList();
    final low = stocked.where((i) => s.onVan(i['item_code']) <= s.lowStockAt).toList();
    final searching = q.trim().isNotEmpty;
    final List<Map<String, dynamic>> shown = searching
        // search covers every item, including ones not on the van
        ? s.items.where((i) {
            final term = q.trim().toLowerCase();
            final byBarcode = s.itemByBarcode(q.trim()) == i['item_code'];
            return byBarcode || '${i['item_name']} ${i['item_code']} ${i['item_group'] ?? ''}'.toLowerCase().contains(term);
          }).toList()
        : switch (filter) {
            'low' => low,
            'sold' => stocked.where((i) => s.soldToday(i['item_code']) > 0).toList(),
            _ => stocked,
          };
    shown.sort((a, b) => s.onVan(b['item_code']).compareTo(s.onVan(a['item_code'])));

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Van stock', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text(s.warehouse, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => switch (v) { 'damage' => const DamagedStockScreen(), 'return' => const SalesReturnScreen(), _ => const StockCountScreen() },
              ),
            ),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'count', child: Text('Stock count (end of day)')),
              PopupMenuItem(value: 'damage', child: Text('Damaged stock')),
              PopupMenuItem(value: 'return', child: Text('Sales return')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: s.sync,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          // ---------- search ----------
          Row(children: [
            Expanded(
              child: TextField(
                controller: _search,
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Find item, code or barcode',
                  suffixIcon: searching
                      ? IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() {
                            _search.clear();
                            q = '';
                          }),
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => q = v),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.ink, minimumSize: const Size(0, 56), padding: const EdgeInsets.symmetric(horizontal: 14)),
                onPressed: () => _scan(s),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          if (!searching) ...[
            // ---------- low stock alert ----------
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
                    onPressed: () => _reload(
                      s,
                      {for (final i in low) i['item_code'] as String: (s.lowStockAt * 3 - s.onVan(i['item_code'])).ceilToDouble()},
                      '${low.length} low items',
                    ),
                    child: const Text('Ask depot to refill'),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
            ],
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'all', label: Text('On van')),
                ButtonSegment(value: 'low', label: Text('Low')),
                ButtonSegment(value: 'sold', label: Text('Sold today')),
              ],
              selected: {filter},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => filter = v.first),
            ),
            const SizedBox(height: 12),
          ] else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('${shown.length} ${shown.length == 1 ? 'item' : 'items'} found · tap for stock in other warehouses',
                  style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            ),
          if (shown.isEmpty)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nothing found', style: TextStyle(color: AppColors.muted)))),
          // ---------- rows ----------
          ...shown.map((i) {
            final code = i['item_code'] as String;
            final qty = s.onVan(code);
            final sold = s.soldToday(code);
            final isLow = qty <= s.lowStockAt;
            final start = qty + sold;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _details(context, s, i),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                    child: Row(children: [
                      ItemPicture(item: i, width: 52, height: 52, radius: BorderRadius.circular(12)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(i['item_name'] ?? code, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: start <= 0 ? 0 : (qty / start).clamp(0, 1),
                              minHeight: 8,
                              backgroundColor: const Color(0xFFE2E8F0),
                              color: isLow ? const Color(0xFFD97706) : AppColors.accent,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('$code · sold today ${sold.toStringAsFixed(0)}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(qty.toStringAsFixed(0), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: qty <= 0 ? AppColors.muted : isLow ? AppColors.warn : AppColors.ink)),
                        Text(qty <= 0 ? 'none on van' : 'on van', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                      ]),
                    ]),
                  ),
                ),
              ),
            );
          }),
        ]),
      ),
    );
  }
}
