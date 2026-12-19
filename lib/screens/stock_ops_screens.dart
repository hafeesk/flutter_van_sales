import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/local_store.dart';
import '../main.dart';
import '../state/app_state.dart';
import 'einvoice_screen.dart';
import 'print_preview.dart';
import 'widgets.dart';

String _q(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// − qty + with tap-to-type.
class QtyStepper extends StatelessWidget {
  final double value;
  final double? max;
  final ValueChanged<double> onChanged;
  const QtyStepper({super.key, required this.value, required this.onChanged, this.max});

  Future<void> _type(BuildContext context) async {
    final c = TextEditingController(text: value == 0 ? '' : _q(value));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quantity'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onSubmitted: (t) => Navigator.pop(ctx, double.tryParse(t) ?? 0),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(c.text) ?? 0), child: const Text('OK')),
        ],
      ),
    );
    if (v != null) onChanged(max == null ? v.clamp(0, 1e9).toDouble() : v.clamp(0, max!).toDouble());
  }

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton.outlined(onPressed: value <= 0 ? null : () => onChanged((value - 1).clamp(0, 1e9).toDouble()), icon: const Icon(Icons.remove)),
        InkWell(
          onTap: () => _type(context),
          child: SizedBox(width: 52, child: Text(_q(value), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        ),
        IconButton.outlined(onPressed: max != null && value + 1 > max! + 0.0005 ? null : () => onChanged(value + 1), icon: const Icon(Icons.add)),
      ]);
}

Widget _card({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) => Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: padding,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: child,
    );

Widget _head(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
    );

Widget _reasonChips(List<String> reasons, String value, ValueChanged<String> onPick) => Wrap(spacing: 8, runSpacing: 8, children: [
      for (final r in reasons) ChoiceChip(label: Text(r), selected: value == r, onSelected: (_) => onPick(r)),
    ]);

/// Pick an item (search by name, code or barcode) from all items.
Future<String?> pickItem(BuildContext context, {bool onVanOnly = false}) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _ItemPicker(onVanOnly: onVanOnly),
    );

class _ItemPicker extends StatefulWidget {
  final bool onVanOnly;
  const _ItemPicker({required this.onVanOnly});
  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final term = q.trim().toLowerCase();
    final list = s.items
        .where((i) => !widget.onVanOnly || s.onVan(i['item_code']) > 0)
        .where((i) => term.isEmpty || s.itemByBarcode(q.trim()) == i['item_code'] || '${i['item_name']} ${i['item_code']}'.toLowerCase().contains(term))
        .take(60)
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .8,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Item name, code or barcode'),
              onChanged: (v) => setState(() => q = v),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final i in list)
                ListTile(
                  title: Text('${i['item_name']}'),
                  subtitle: Text('${i['item_code']} · on van ${_q(s.onVan(i['item_code']))}'),
                  trailing: Text(s.money(s.priceOf(i['item_code']))),
                  onTap: () => Navigator.pop(context, i['item_code'] as String),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

// =====================================================================================
// Sales return
// =====================================================================================

/// Customer returns: against one of their van invoices (or without), each
/// line Good (back on the van) or Damaged (to the damaged warehouse), and the
/// money as credit on their account or paid back now.
class SalesReturnScreen extends StatefulWidget {
  final String? customer;
  const SalesReturnScreen({super.key, this.customer});
  @override
  State<SalesReturnScreen> createState() => _SalesReturnScreenState();
}

class _SalesReturnScreenState extends State<SalesReturnScreen> {
  String? customer;
  String? against; // invoice name or local:<id>; null = without invoice
  Map<String, dynamic>? againstDoc;
  final lines = <String, Map<String, dynamic>>{}; // item_code -> {qty, rate, condition, max?}
  String refund = 'credit';
  String reason = 'Expired';
  String q = '';
  bool busy = false;

  static const reasons = ['Expired', 'Damaged', 'Wrong item', 'Not needed', 'Other'];

  @override
  void initState() {
    super.initState();
    customer = widget.customer;
  }

  String _ref(Map<String, dynamic> d) => (d['name'] ?? '').toString().isNotEmpty && d['status'] == 'synced' ? d['name'].toString() : 'local:${d['localId']}';

  void _chooseInvoice(AppState s, Map<String, dynamic>? d) => setState(() {
        lines.clear();
        againstDoc = d;
        against = d == null ? null : _ref(d);
        if (d == null) return;
        final done = s.returnedAgainst(against!);
        final sold = <String, Map<String, dynamic>>{};
        for (final l in LocalStore.list(d['lines'])) {
          final c = l['item_code'].toString();
          final prev = sold[c];
          sold[c] = {
            'item_name': l['item_name'] ?? c,
            'sold': (prev?['sold'] ?? 0.0) + (l['qty'] as num).toDouble().abs(),
            'rate': (l['rate'] as num?)?.toDouble() ?? s.priceOf(c),
          };
        }
        sold.forEach((c, v) {
          final max = (v['sold'] as double) - (done[c] ?? 0);
          if (max > 0.0005) lines[c] = {'item_name': v['item_name'], 'qty': 0.0, 'rate': v['rate'], 'condition': 'good', 'max': max};
        });
      });

  Future<void> _save(AppState s) async {
    final rows = lines.entries.where((e) => (e.value['qty'] as double) > 0).toList();
    if (rows.isEmpty) return toast(context, 'Set the quantity being returned', error: true);
    setState(() => busy = true);
    try {
      final id = await s.saveReturn(
        customer: customer!,
        against: against,
        refund: refund,
        reason: reason,
        lines: [
          for (final e in rows)
            {'item_code': e.key, 'item_name': e.value['item_name'], 'qty': e.value['qty'], 'rate': e.value['rate'], 'condition': e.value['condition']}
        ],
      );
      if (!mounted) return;
      final doc = s.localDoc(id)!;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.assignment_return, color: AppColors.good, size: 40),
          title: Text('Return of ${s.money(doc['grand'] as num)} ${s.currency}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(refund == 'credit' ? 'Taken off ${s.customerName(customer)}\'s account.' : 'Pay back ${s.money(doc['grand'] as num)} by $refund now.',
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ErpNumber(id, label: 'Credit note no'),
            EinvoicePanel(doc),
          ]),
          actions: [
            TextButton.icon(
              onPressed: () async {
                final now = s.localDoc(id) ?? doc;
                try {
                  await printWithPreview(ctx, invoiceDocs(s, {...now, 'is_return': true}, what: 'invoice'), copies: 1);
                } catch (e) {
                  if (ctx.mounted) toast(ctx, e.toString(), error: true);
                }
              },
              icon: const Icon(Icons.print_outlined),
              label: const Text('Print credit note'),
            ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (customer == null) return _customerStep(s);
    final net = lines.values.fold(0.0, (a, l) => a + (l['qty'] as double) * (l['rate'] as double));
    final total = s.round(net + s.round(net * s.taxRate / 100));
    final invoices = s.returnableInvoices(customer!);
    final modes = (s.profile['modes'] as List? ?? []).map((m) => m['mode'].toString()).toList();
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Sales return', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text(s.customerName(customer), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _head('Returned from'),
        SizedBox(
          height: 70,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _invChip(s, null, 'Without invoice', 'any item, today\'s price'),
            for (final d in invoices.take(20))
              _invChip(s, d, (d['name'] ?? 'Not synced').toString(), '${DateFormat('d MMM').format(DateTime.parse(d['date']))} · ${s.money(d['grand'] as num)}'),
          ]),
        ),
        _head('Items'),
        if (against != null && lines.isEmpty) const Text('Everything on this invoice has already been returned.', style: TextStyle(color: AppColors.muted)),
        for (final e in lines.entries) _lineCard(s, e.key, e.value),
        if (against == null)
          OutlinedButton.icon(
            onPressed: () async {
              final code = await pickItem(context);
              if (code == null) return;
              setState(() => lines.putIfAbsent(code, () => {'item_name': s.item(code)?['item_name'] ?? code, 'qty': 1.0, 'rate': s.priceOf(code), 'condition': 'good'}));
            },
            icon: const Icon(Icons.add),
            label: const Text('Add item'),
          ),
        _head('Reason'),
        _reasonChips(reasons, reason, (r) => setState(() => reason = r)),
        _head('Money'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ChoiceChip(label: const Text('Credit to account'), selected: refund == 'credit', onSelected: (_) => setState(() => refund = 'credit')),
          for (final m in modes) ChoiceChip(label: Text('Pay back · $m'), selected: refund == m, onSelected: (_) => setState(() => refund = m)),
        ]),
        const SizedBox(height: 90),
      ]),
      bottomNavigationBar: BottomActions(children: [
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60)),
          onPressed: busy || total <= 0 ? null : () => _save(s),
          child: Text(busy ? 'Saving…' : 'Save return · ${s.money(total)} ${s.currency}'),
        ),
      ]),
    );
  }

  Widget _invChip(AppState s, Map<String, dynamic>? d, String title, String sub) {
    final sel = d == null ? against == null : againstDoc?['localId'] == d['localId'];
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _chooseInvoice(s, d),
        child: Container(
          width: 160,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: sel ? AppColors.accentBg : Colors.white,
            border: Border.all(color: sel ? AppColors.accent : AppColors.line, width: 2),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
      ),
    );
  }

  Widget _lineCard(AppState s, String code, Map<String, dynamic> l) => _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('${l['item_name']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
            if (against == null) IconButton(onPressed: () => setState(() => lines.remove(code)), icon: const Icon(Icons.close)),
          ]),
          Text('${s.money(l['rate'] as num)} each${l['max'] != null ? ' · up to ${_q(l['max'] as double)}' : ''}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 8),
          Row(children: [
            QtyStepper(value: l['qty'] as double, max: l['max'] as double?, onChanged: (v) => setState(() => l['qty'] = v)),
            const Spacer(),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'good', label: Text('Good')),
                ButtonSegment(value: 'damaged', label: Text('Damaged')),
              ],
              selected: {l['condition'] as String},
              onSelectionChanged: (v) => setState(() => l['condition'] = v.first),
            ),
          ]),
        ]),
      );

  Widget _customerStep(AppState s) {
    final term = q.trim().toLowerCase();
    final list = s.customers
        .where((c) => term.isEmpty || '${c['customer_name']} ${c['name']} ${c['mobile_no'] ?? ''}'.toLowerCase().contains(term))
        .take(80)
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Sales return · customer', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          autofocus: true,
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Customer name, code or mobile'),
          onChanged: (v) => setState(() => q = v),
        ),
        const SizedBox(height: 8),
        for (final c in list)
          ListTile(
            title: Text('${c['customer_name'] ?? c['name']}'),
            subtitle: Text('Owes ${s.money(s.outstanding(c['name']))}'),
            onTap: () => setState(() => customer = c['name'] as String),
          ),
      ]),
    );
  }
}

// =====================================================================================
// Damaged stock
// =====================================================================================

/// Damaged / expired stock found in the van: out of van stock into the
/// damaged warehouse (or written off when the POS Profile has none).
class DamagedStockScreen extends StatefulWidget {
  const DamagedStockScreen({super.key});
  @override
  State<DamagedStockScreen> createState() => _DamagedStockScreenState();
}

class _DamagedStockScreenState extends State<DamagedStockScreen> {
  final qty = <String, double>{};
  String reason = 'Broken';
  bool busy = false;
  static const reasons = ['Broken', 'Expired', 'Leaking', 'Spoiled', 'Other'];

  Future<void> _save(AppState s) async {
    setState(() => busy = true);
    try {
      final id = await s.saveDamage(qty, reason: reason);
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.broken_image_outlined, color: AppColors.warn, size: 40),
          title: const Text('Damaged stock saved'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(s.damagedWarehouse.isEmpty ? 'Written off from the van stock.' : 'Moved from the van to ${s.damagedWarehouse}.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ErpNumber(id, label: 'Stock entry no'),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final value = qty.entries.fold(0.0, (a, e) => a + e.value * s.priceOf(e.key));
    final today = s.stockDocsToday('damage');
    return Scaffold(
      appBar: AppBar(title: const Text('Damaged stock', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(s.damagedWarehouse.isEmpty ? 'Goes out of van stock as a write-off.' : 'Moves out of ${s.warehouse} into ${s.damagedWarehouse}.',
            style: const TextStyle(color: AppColors.muted)),
        _head('Items'),
        for (final e in qty.entries)
          _card(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${s.item(e.key)?['item_name'] ?? e.key}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  Text('On van ${_q(s.onVan(e.key))}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              QtyStepper(value: e.value, max: s.onVan(e.key), onChanged: (v) => setState(() {
                    if (v <= 0) {
                      qty.remove(e.key);
                    } else {
                      qty[e.key] = v;
                    }
                  })),
            ]),
          ),
        OutlinedButton.icon(
          onPressed: () async {
            final code = await pickItem(context, onVanOnly: true);
            if (code != null) setState(() => qty.putIfAbsent(code, () => 1));
          },
          icon: const Icon(Icons.add),
          label: const Text('Add damaged item'),
        ),
        _head('Reason'),
        _reasonChips(reasons, reason, (r) => setState(() => reason = r)),
        if (today.isNotEmpty) ...[
          _head('Today'),
          for (final d in today)
            _card(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(LocalStore.list(d['lines']).map((l) => '${l['item_name']} × ${_q(l['qty'] as num)}').join(', '),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${d['reason']} · ${d['name'] ?? 'waiting to sync'}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
        ],
        const SizedBox(height: 90),
      ]),
      bottomNavigationBar: BottomActions(children: [
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60), backgroundColor: AppColors.ink),
          onPressed: busy || qty.isEmpty ? null : () => _save(s),
          child: Text(busy ? 'Saving…' : 'Save damaged · ${s.money(value)} ${s.currency}'),
        ),
      ]),
    );
  }
}

// =====================================================================================
// End-of-day stock count
// =====================================================================================

/// Physical count of the van at day end: counted vs expected per item, the
/// variance in qty and value, then (POS Profile setting) adjust stock, send
/// for supervisor review, or record only.
class StockCountScreen extends StatefulWidget {
  const StockCountScreen({super.key});
  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  final counted = <String, double>{};
  String filter = 'all'; // all | todo | diff
  String q = '';
  final note = TextEditingController();
  bool busy = false;

  String _modeText(String m) => switch (m) {
        'Adjust stock' => 'Differences are adjusted in ERPNext straight away.',
        'Record only' => 'The count is recorded for the office; stock is not changed.',
        _ => 'Differences go to a supervisor to approve (Draft Stock Reconciliation).',
      };

  Future<void> _save(AppState s, List<Map<String, dynamic>> items) async {
    final diffs = counted.entries.where((e) => (e.value - s.onVan(e.key)).abs() > 0.0005).toList();
    final missing = items.where((i) => !counted.containsKey(i['item_code'])).length;
    final value = diffs.fold(0.0, (a, e) => a + (e.value - s.onVan(e.key)) * s.priceOf(e.key));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Finish stock count?'),
        content: Text([
          '${counted.length} items counted${missing > 0 ? ', $missing not counted (left as they are)' : ''}.',
          diffs.isEmpty ? 'No differences.' : '${diffs.length} items differ · variance ${value >= 0 ? '+' : ''}${s.money(value)} ${s.currency}.',
          _modeText(s.stockCountMode),
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep counting')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Finish')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => busy = true);
    try {
      final id = await s.saveStockCount(Map.of(counted), note: note.text.trim());
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.fact_check_outlined, color: AppColors.good, size: 40),
          title: const Text('Stock count saved'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_modeText(s.stockCountMode), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ErpNumber(id, label: 'Reconciliation no'),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final all = s.items.where((i) => s.onVan(i['item_code']) > 0.0005 || counted.containsKey(i['item_code'])).toList()
      ..sort((a, b) => '${a['item_name']}'.compareTo('${b['item_name']}'));
    double diff(String c) => (counted[c] ?? s.onVan(c)) - s.onVan(c);
    final term = q.trim().toLowerCase();
    final shown = all.where((i) {
      final c = i['item_code'] as String;
      if (term.isNotEmpty && !(s.itemByBarcode(q.trim()) == c || '${i['item_name']} $c'.toLowerCase().contains(term))) return false;
      return switch (filter) { 'todo' => !counted.containsKey(c), 'diff' => counted.containsKey(c) && diff(c).abs() > 0.0005, _ => true };
    }).toList();
    final short = counted.keys.where((c) => diff(c) < -0.0005);
    final over = counted.keys.where((c) => diff(c) > 0.0005);
    final shortVal = short.fold(0.0, (a, c) => a + diff(c) * s.priceOf(c));
    final overVal = over.fold(0.0, (a, c) => a + diff(c) * s.priceOf(c));
    final done = s.stockDocsToday('stock_count');

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Stock count', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text('${s.warehouse} · ${s.stockCountMode}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              for (final i in all) {
                counted.putIfAbsent(i['item_code'], () => s.onVan(i['item_code']));
              }
            }),
            child: const Text('Rest as expected'),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (done.isNotEmpty)
          _card(
            child: Text(
                'Already counted today at ${DateFormat('HH:mm').format(DateTime.parse(done.first['created']))} · variance ${s.money(done.first['variance_value'] as num? ?? 0)}. A new count replaces nothing — it adds another.',
                style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          ),
        Row(children: [
          _stat('Counted', '${counted.length}/${all.length}', AppColors.ink),
          _stat('Short', '${short.length} · ${s.money(shortVal)}', AppColors.bad),
          _stat('Over', '${over.length} · ${s.money(overVal)}', AppColors.good),
        ]),
        const SizedBox(height: 10),
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Find item or scan code', isDense: true),
          onChanged: (v) => setState(() => q = v),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final (k, l) in [('all', 'All'), ('todo', 'Not counted'), ('diff', 'Differences')])
            ChoiceChip(label: Text(l), selected: filter == k, onSelected: (_) => setState(() => filter = k)),
        ]),
        const SizedBox(height: 8),
        for (final i in shown) _row(s, i['item_code'] as String, '${i['item_name']}', diff(i['item_code'] as String)),
        OutlinedButton.icon(
          onPressed: () async {
            final code = await pickItem(context);
            if (code != null) setState(() => counted.putIfAbsent(code, () => 1));
          },
          icon: const Icon(Icons.add),
          label: const Text('Found an item not on the list'),
        ),
        const SizedBox(height: 12),
        TextField(controller: note, decoration: const InputDecoration(labelText: 'Note for the office (optional)'), maxLines: 2),
        const SizedBox(height: 90),
      ]),
      bottomNavigationBar: BottomActions(children: [
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60)),
          onPressed: busy || counted.isEmpty ? null : () => _save(s, all),
          child: Text(busy ? 'Saving…' : 'Finish count'),
        ),
      ]),
    );
  }

  Widget _stat(String l, String v, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            FittedBox(child: Text(v, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c))),
          ]),
        ),
      );

  Widget _row(AppState s, String code, String name, double d) {
    final isCounted = counted.containsKey(code);
    final color = !isCounted ? AppColors.muted : d < -0.0005 ? AppColors.bad : d > 0.0005 ? AppColors.good : AppColors.ink;
    return _card(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            Text(
              'Expected ${_q(s.onVan(code))}${isCounted ? ' · ${d.abs() < 0.0005 ? 'OK' : '${d > 0 ? '+' : ''}${_q(d)} (${s.money(d * s.priceOf(code))})'}' : ''}',
              style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w600),
            ),
          ]),
        ),
        if (!isCounted)
          OutlinedButton(onPressed: () => setState(() => counted[code] = s.onVan(code)), child: const Text('OK'))
        else
          const SizedBox.shrink(),
        QtyStepper(value: counted[code] ?? 0, onChanged: (v) => setState(() => counted[code] = v)),
      ]),
    );
  }
}
