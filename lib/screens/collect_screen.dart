import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'widgets.dart';

class CollectScreen extends StatefulWidget {
  const CollectScreen({super.key});
  @override
  State<CollectScreen> createState() => _CollectScreenState();
}

class _CollectScreenState extends State<CollectScreen> {
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  String? _mode;
  String? _forCustomer; // customer the amount field was prefilled for
  bool _busy = false;

  Future<void> _confirm(AppState s, String customer, List<Map<String, dynamic>> open) async {
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    final total = open.fold(0.0, (a, r) => a + (r['amount'] as double));
    if (amount <= 0) {
      toast(context, 'Enter an amount', error: true);
      return;
    }
    if (amount > total + 0.0005) {
      toast(context, 'More than the outstanding ${s.money(total)}', error: true);
      return;
    }
    if (_mode == null) {
      toast(context, 'Choose a payment mode', error: true);
      return;
    }

    // allocate oldest first
    var left = amount;
    final allocations = <Map<String, dynamic>>[];
    for (final r in open) {
      if (left <= 0.0005) break;
      final a = s.round(left < r['amount'] ? left : r['amount']);
      allocations.add({'ref': r['ref'], 'amount': a});
      left = s.round(left - a);
    }
    setState(() => _busy = true);
    try {
      await s.savePayment(customer: customer, mode: _mode!, amount: amount, allocations: allocations, referenceNo: _ref.text.trim());
      if (!mounted) return;
      toast(context, 'Payment of ${s.money(amount)} recorded');
      _ref.clear();
      _forCustomer = null;
      Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final customer = s.cartCustomer;
    final open = customer == null ? <Map<String, dynamic>>[] : s.openFor(customer);
    final total = s.round(open.fold(0.0, (a, r) => a + (r['amount'] as double)));
    final modes = (s.profile['modes'] as List? ?? []).map((m) => m['mode'] as String).toList();
    _mode ??= modes.isNotEmpty ? modes.first : null;
    if (customer != _forCustomer) {
      _forCustomer = customer;
      _amount.text = total > 0 ? s.money(total) : '';
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Collect Payment', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Text(customer == null ? 'Choose a customer' : s.customerName(customer), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        actions: [
          TextButton(
            onPressed: () async {
              final c = await pickCustomer(context);
              if (c != null) s.selectCustomer(c);
            },
            child: Text(customer == null ? 'Choose' : 'Change'),
          ),
        ],
      ),
      body: customer == null
          ? const Center(child: Text('Choose a customer to collect from', style: TextStyle(color: AppColors.muted)))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(16)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Amount to collect', style: TextStyle(fontSize: 12, color: Color(0xFFC7CDD6))),
                    TextField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: Colors.white),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        suffixText: s.currency,
                        suffixStyle: const TextStyle(color: Color(0xFFC7CDD6), fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text('Total outstanding ${s.money(total)}', style: const TextStyle(fontSize: 12, color: Color(0xFFC7CDD6))),
                  ]),
                ),
                const SizedBox(height: 16),
                const Text('Mode of payment', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                if (modes.isEmpty) const Text('No payment modes with an account in the POS Profile', style: TextStyle(color: AppColors.warn)),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: modes
                      .map((m) => ChoiceChip(
                            label: Text(m),
                            selected: _mode == m,
                            onSelected: (_) => setState(() => _mode = m),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 16),
                const Text('Allocated against (oldest first)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: open.isEmpty
                        ? [const ListTile(title: Text('No open invoices'))]
                        : open
                            .map((r) => ListTile(
                                  title: Text(r['label'], style: const TextStyle(fontWeight: FontWeight.w600)),
                                  subtitle: Text(
                                    'Due ${r['due_date'] ?? '-'}',
                                    style: TextStyle(color: (r['due_date'] ?? '').toString().compareTo(s.today) < 0 ? AppColors.warn : AppColors.muted),
                                  ),
                                  trailing: Text(s.money(r['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                                ))
                            .toList(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _ref,
                  decoration: const InputDecoration(labelText: 'Reference / cheque no. (optional)', filled: true, fillColor: Colors.white),
                ),
              ],
            ),
      bottomNavigationBar: customer == null || open.isEmpty
          ? null
          : Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: FilledButton(
                onPressed: _busy ? null : () => _confirm(s, customer, open),
                child: const Text('Confirm payment'),
              ),
            ),
    );
  }
}
