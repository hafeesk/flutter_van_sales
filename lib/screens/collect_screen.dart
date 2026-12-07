import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../services/printer.dart';
import '../state/app_state.dart';
import 'print_preview.dart';
import 'widgets.dart';

/// Simple payment collection: customer → amount → how they paid → confirm.
/// The money is applied to the customer's oldest invoices first.
class CollectScreen extends StatefulWidget {
  const CollectScreen({super.key});
  @override
  State<CollectScreen> createState() => _CollectScreenState();
}

class _CollectScreenState extends State<CollectScreen> {
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  String? _mode;
  String? _filledFor; // customer the amount was pre-filled for
  bool _busy = false, _showAllModes = false, _onAccount = false;

  // ---------- payment mode helpers ----------
  String _type(AppState s, String m) =>
      ((s.profile['modes'] as List? ?? []).cast<Map>().firstWhere((r) => r['mode'] == m, orElse: () => {})['type'] ?? '').toString();
  bool _isCheque(String m) => RegExp(r'cheque|check|pdc', caseSensitive: false).hasMatch(m);
  bool _isCash(AppState s, String m) => !_isCheque(m) && (_type(s, m) == 'Cash' || m.toLowerCase().contains('cash'));
  IconData _icon(AppState s, String m) {
    if (_isCheque(m)) return Icons.receipt_long_outlined;
    if (RegExp(r'card|visa|mada', caseSensitive: false).hasMatch(m)) return Icons.credit_card;
    return switch (_type(s, m)) { 'Cash' => Icons.payments_outlined, 'Phone' => Icons.phone_iphone, _ => Icons.account_balance_outlined };
  }

  List<String> _modes(AppState s) {
    final list = (s.profile['modes'] as List? ?? []).map((m) => m['mode'].toString()).toList();
    int rank(String m) => _isCash(s, m) ? 0 : _isCheque(m) ? 2 : 1;
    final idx = list.asMap().entries.toList()..sort((a, b) => rank(a.value) != rank(b.value) ? rank(a.value) - rank(b.value) : a.key - b.key);
    return idx.map((e) => e.value).toList();
  }

  double _num(String t) => double.tryParse(t.trim().replaceAll(',', '')) ?? 0;

  /// Oldest invoices first.
  List<Map<String, dynamic>> _allocate(AppState s, List<Map<String, dynamic>> open, double amount) {
    var left = amount;
    final out = <Map<String, dynamic>>[];
    for (final r in open) {
      if (left <= 0.0005) break;
      final a = s.round(left < (r['amount'] as double) ? left : r['amount'] as double);
      out.add({'ref': r['ref'], 'label': r['label'], 'amount': a});
      left = s.round(left - a);
    }
    return out;
  }

  Future<void> _confirm(AppState s, String customer, List<Map<String, dynamic>> open, double total) async {
    final amount = _num(_amount.text);
    if (amount <= 0) return toast(context, 'Enter the amount received', error: true);
    if (_mode == null) return toast(context, 'Choose how they paid', error: true);
    if (_isCheque(_mode!) && _ref.text.trim().isEmpty) return toast(context, 'Enter the cheque number', error: true);

    final allocations = _onAccount || total <= 0 ? <Map<String, dynamic>>[] : _allocate(s, open, amount > total ? total : amount);
    setState(() => _busy = true);
    try {
      final doc = await s.savePayment(
        customer: customer,
        mode: _mode!,
        amount: amount,
        allocations: allocations,
        referenceNo: _ref.text.trim(),
      );
      if (!mounted) return;
      await _done(s, customer, amount, doc);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _done(AppState s, String customer, double amount, Map<String, dynamic> doc) async {
    final remaining = s.outstanding(customer);
    final onAcc = (doc['allocations'] as List).isEmpty;
    await showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(color: AppColors.goodBg, shape: BoxShape.circle),
                child: const Icon(Icons.check_rounded, size: 44, color: AppColors.good),
              ),
            ),
            const SizedBox(height: 12),
            Text('${s.money(amount)} ${s.currency} received', textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              '${s.customerName(customer)} · ${onAcc ? 'on account · ' : ''}${remaining > 0 ? 'invoices open ${s.money(remaining)}' : 'no invoices open'}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: AppColors.muted),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
                onPressed: PrinterService.isSetUp || PrinterService.preview
                    ? () async {
                        try {
                          final ok = await printWithPreview(ctx, paymentDocs(s, doc));
                          if (ok && ctx.mounted) toast(ctx, 'Receipt printed');
                        } catch (e) {
                          if (ctx.mounted) toast(ctx, e.toString(), error: true);
                        }
                      }
                    : null,
                icon: const Icon(Icons.print_outlined),
                label: Text(PrinterService.isSetUp || PrinterService.preview ? 'Preview & print receipt' : 'No printer set up'),
              ),
            const SizedBox(height: 10),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          ]),
        ),
      ),
    );
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final customer = s.cartCustomer;
    final open = customer == null ? <Map<String, dynamic>>[] : s.openFor(customer);
    final total = s.round(open.fold(0.0, (a, r) => a + (r['amount'] as double)));
    final modes = _modes(s);
    _mode ??= modes.isNotEmpty ? modes.first : null;
    if (customer != _filledFor) {
      _filledFor = customer;
      _amount.text = total > 0 ? s.money(total) : '';
      _onAccount = total <= 0;
    }
    final onAccount = _onAccount || total <= 0;
    final amount = _num(_amount.text);
    final allocations = onAccount ? <Map<String, dynamic>>[] : _allocate(s, open, amount > total ? total : amount);
    final applied = allocations.fold<double>(0, (a, r) => a + (r['amount'] as num).toDouble());
    final extra = s.round(amount - applied);
    final many = modes.length > 4;
    var shownModes = many && !_showAllModes ? modes.take(4).toList() : modes;
    if (_mode != null && !shownModes.contains(_mode)) shownModes = [...shownModes.take(3), _mode!];

    return Scaffold(
      appBar: AppBar(title: const Text('Collect money', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        // ---------- 1. customer ----------
        _label('1', 'Customer'),
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              final c = await pickCustomer(context);
              if (c != null) s.selectCustomer(c);
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: customer == null
                  ? const Row(children: [
                      Icon(Icons.person_search_outlined, color: AppColors.accent),
                      SizedBox(width: 10),
                      Expanded(child: Text('Choose customer', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.accent))),
                      Icon(Icons.chevron_right, color: AppColors.accent),
                    ])
                  : Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.customerName(customer), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(total > 0 ? 'Owes ${s.money(total)} ${s.currency} · ${open.length} ${open.length == 1 ? 'invoice' : 'invoices'}' : 'Owes nothing',
                              style: const TextStyle(fontSize: 14, color: AppColors.muted)),
                        ]),
                      ),
                      const Text('Change', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.accent)),
                    ]),
            ),
          ),
        ),
        if (customer != null) ...[
          // ---------- 2. amount ----------
          const SizedBox(height: 18),
          _label('2', 'Amount received'),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
            decoration: InputDecoration(suffixText: s.currency),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          if (total > 0) Wrap(spacing: 8, runSpacing: 8, children: [
            _quick('Full ${s.money(total)}', () => _amount.text = s.money(total)),
            if (open.length > 1) _quick('Oldest invoice ${s.money(open.first['amount'] as num)}', () => _amount.text = s.money(open.first['amount'] as num)),
          ]),

          // ---------- apply to invoices or keep on account ----------
          const SizedBox(height: 14),
          if (total > 0)
            SegmentedButton<bool>(
              style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48), textStyle: const TextStyle(fontWeight: FontWeight.w700)),
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.receipt_long_outlined), label: Text('Pay invoices')),
                ButtonSegment(value: true, icon: Icon(Icons.account_balance_wallet_outlined), label: Text('On account')),
              ],
              selected: {_onAccount},
              onSelectionChanged: (v) => setState(() => _onAccount = v.first),
            ),
          if (onAccount)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(12)),
              child: Text(
                total > 0
                    ? 'Saved to the customer account without picking an invoice. The office can match it to invoices later in ERPNext.'
                    : 'No open invoices. The money is kept on the customer account as an advance.',
                style: const TextStyle(fontSize: 13.5, color: AppColors.ink),
              ),
            ),

          // ---------- 3. how they paid ----------
          const SizedBox(height: 18),
          _label('3', 'How they paid'),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.6,
            children: shownModes.map((m) {
              final on = m == _mode;
              final fg = on ? const Color(0xFF1D4ED8) : AppColors.ink;
              return Material(
                color: on ? AppColors.accentBg : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: on ? AppColors.accent : AppColors.line, width: on ? 3 : 1.5),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _mode = m),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(children: [
                      Icon(_icon(s, m), color: fg, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(m, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.2, color: fg)),
                      ),
                      if (on) Icon(Icons.check_circle, size: 20, color: fg),
                    ]),
                  ),
                ),
              );
            }).toList(),
          ),
          if (many)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _showAllModes = !_showAllModes),
                icon: Icon(_showAllModes ? Icons.expand_less : Icons.expand_more),
                label: Text(_showAllModes ? 'Show fewer' : '${modes.length - shownModes.length} more ways to pay',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          if (_mode != null && !_isCash(s, _mode!)) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _ref,
              decoration: InputDecoration(labelText: _isCheque(_mode!) ? 'Cheque number' : 'Transfer / card reference (optional)'),
            ),
          ],

          // ---------- applied to ----------
          if (allocations.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Pays off (oldest first)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
                const SizedBox(height: 6),
                ...allocations.map((a) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(children: [
                        Expanded(child: Text(a['label'].toString(), style: const TextStyle(fontSize: 14))),
                        Text(s.money(a['amount'] as num), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      ]),
                    )),
                if (extra > 0.0005)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('${s.money(extra)} extra kept on account as advance', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  ),
                if (amount > 0 && amount < total - 0.0005)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Still owes ${s.money(total - amount)} after this', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  ),
              ]),
            ),
          ],
        ],
      ]),
      bottomNavigationBar: customer == null
          ? null
          : BottomActions(children: [
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.good),
                onPressed: _busy || amount <= 0 ? null : () => _confirm(s, customer, open, total),
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : Text('✓ Confirm ${s.money(amount)} received'),
              ),
            ]),
    );
  }

  Widget _label(String n, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          CircleAvatar(radius: 12, backgroundColor: AppColors.accent, child: Text(n, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white))),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _quick(String label, VoidCallback onTap) => ActionChip(
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        onPressed: () => setState(onTap),
      );
}
