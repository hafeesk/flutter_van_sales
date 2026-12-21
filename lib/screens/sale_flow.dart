import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart';
import '../services/printer.dart';
import '../state/app_state.dart';
import 'car_wash.dart';
import 'edit_line_sheet.dart';
import 'invoice_screen.dart';
import 'new_customer_screen.dart';
import 'print_preview.dart';
import 'widgets.dart';

/// Starts a sale. With [customer] it skips step 1 and opens the item grid.
void startSale(BuildContext context, {String? customer}) {
  if (!licenseAllows(context)) return;
  final s = context.read<AppState>();
  if (s.editingDraftId != null) s.clearCart(); // a new sale is not the draft being edited
  if (customer != null) {
    if (s.cartCustomer != customer) s.clearCart();
    s.selectCustomer(customer);
    Navigator.push(context, MaterialPageRoute(builder: (_) => const ItemsStep()));
  } else {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomerStep()));
  }
}

PreferredSizeWidget flowBar(BuildContext context, String title, {Widget? trailing}) => AppBar(
      backgroundColor: Colors.white,
      toolbarHeight: 64,
      title: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      actions: [if (trailing != null) Padding(padding: const EdgeInsets.only(right: 12), child: trailing)],
    );

// ============================================================ 1 · Customer
class CustomerStep extends StatefulWidget {
  const CustomerStep({super.key});
  @override
  State<CustomerStep> createState() => _CustomerStepState();
}

class _CustomerStepState extends State<CustomerStep> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    bool match(Map<String, dynamic> c) =>
        q.isEmpty || searchMatch('${c['customer_name']} ${c['name']} ${c['mobile_no'] ?? ''} ${c['tax_id'] ?? ''}', q);
    final route = s.customers.where((c) => !s.visitedToday(c['name']) && match(c)).take(q.isEmpty ? 3 : 50).toList();
    final others = q.isEmpty ? s.customers.where((c) => !route.contains(c)).toList() : <Map<String, dynamic>>[];

    return Scaffold(
      appBar: flowBar(context, 'New sale'),
      body: Column(children: [
        const StepHeader(1),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text('Who are you selling to?', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Customer name, code or mobile'),
              style: const TextStyle(fontSize: 16),
              onChanged: (v) => setState(() => q = v),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => _newCustomer(context, s),
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(q.trim().isNotEmpty && route.isEmpty ? 'Add "${q.trim()}" as new customer' : 'New customer'),
            ),
            const SizedBox(height: 16),
            if (route.isNotEmpty) _label(q.isEmpty ? 'NEXT ON YOUR ROUTE' : 'MATCHES'),
            ...route.map((c) => _row(context, s, c)),
            if (others.isNotEmpty) _label('OTHER CUSTOMERS'),
            ...others.map((c) => _row(context, s, c)),
          ]),
        ),
      ]),
    );
  }

  Future<void> _newCustomer(BuildContext context, AppState s) async {
    final ref = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => NewCustomerScreen(initialName: q.trim())));
    if (ref == null || !context.mounted) return;
    s.clearCart();
    s.selectCustomer(ref);
    Navigator.push(context, MaterialPageRoute(builder: (_) => const ItemsStep()));
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted, letterSpacing: .5)),
      );

  Widget _row(BuildContext context, AppState s, Map<String, dynamic> c) {
    final st = s.customerStatus(c['name']);
    final name = (c['customer_name'] ?? c['name']).toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (s.cartCustomer != c['name']) s.clearCart();
            s.selectCustomer(c['name']);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const ItemsStep()));
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: const Color(0xFFE0E7FF),
                child: Text(name.split(' ').take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF3730A3))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    [if (c['name'] != name && !c['name'].toString().startsWith('local:')) c['name'], c['mobile_no']]
                        .where((e) => (e ?? '').toString().isNotEmpty)
                        .join(' · '),
                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                ]),
              ),
              StatusChip(st.label, st.kind),
            ]),
          ),
        ),
      ),
    );
  }
}

// ============================================================ 3 · Review
class ReviewStep extends StatelessWidget {
  const ReviewStep({super.key});

  Future<void> _draft(BuildContext context, AppState s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save as draft?'),
        content: const Text('The invoice goes to ERPNext as a Draft. It is not submitted: no stock moves and no payment is taken until someone submits it in ERPNext.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), onPressed: () => Navigator.pop(ctx, true), child: const Text('Save draft')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final id = await s.saveInvoice(onCredit: true, draft: true);
      if (!context.mounted) return;
      Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => SaleDone(invoiceId: id)), (r) => r.isFirst);
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _credit(BuildContext context, AppState s) async {
    if (!await confirmSubmit(context, s, 'Added to ${s.customerName(s.cartCustomer)}\'s account (credit).')) return;
    if (!context.mounted) return;
    try {
      final id = await s.saveInvoice(onCredit: true);
      if (!context.mounted) return;
      Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => SaleDone(invoiceId: id)), (r) => r.isFirst);
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cust = s.cartCustomer!;
    final left = s.creditLeft(cust);
    final creditOk = left == null || left >= s.cartGrand;
    final creditText = left == null ? 'No credit limit set' : creditOk ? '${s.money(left)} credit left' : 'Not enough credit (${s.money(left)} left)';

    return Scaffold(
      appBar: flowBar(context, s.customerName(cust)),
      body: Column(children: [
        const StepHeader(3),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (s.editingDraftId != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(12)),
                child: const Text('Editing a draft invoice. "Save as draft" keeps it a draft; "Pays now" or "Add to their account" submits it.',
                    style: TextStyle(fontSize: 13)),
              ),
            if (s.isCarWash) const VehicleCard(),
            Row(children: [
              const Expanded(child: Text('Check the order', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('+ Add more', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 8),
            if (s.cart.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No items yet', style: TextStyle(color: AppColors.muted)))),
            ...s.cart.keys.map((code) {
              final it = s.item(code) ?? {'item_code': code, 'item_name': code};
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Dismissible(
                  key: ValueKey(code),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    decoration: BoxDecoration(color: AppColors.badBg, borderRadius: BorderRadius.circular(16)),
                    child: const Text('Remove', style: TextStyle(color: AppColors.bad, fontWeight: FontWeight.w700)),
                  ),
                  onDismissed: (_) => s.setQty(code, 0),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        ItemPicture(item: it, width: 48, height: 48, radius: BorderRadius.circular(10)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(it['item_name'] ?? code, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                            if (!s.isCarWash) Text('${fmtQty(s.onVan(code))} on van', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          style: IconButton.styleFrom(backgroundColor: AppColors.badBg, foregroundColor: AppColors.bad, minimumSize: const Size(44, 44)),
                          onPressed: () => s.setQty(code, 0),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      InlineLineEditor(key: ValueKey('review-$code'), code: code),
                    ]),
                  ),
                ),
              );
            }),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: Column(children: [
                _sum('Items', s.money(s.cartNet)),
                if (s.taxRate > 0) _sum('VAT ${s.taxRate.toStringAsFixed(s.taxRate % 1 == 0 ? 0 : 2)}%', s.money(s.cartTax)),
                const Divider(height: 20),
                Row(children: [
                  const Expanded(child: Text('Total', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
                  Text('${s.money(s.cartGrand)} ', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                  Text(s.currency, style: const TextStyle(fontSize: 14, color: AppColors.muted)),
                ]),
              ]),
            ),
          ]),
        ),
      ]),
      bottomNavigationBar: BottomActions(children: [
        const Text('How will they pay?', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: s.cart.isEmpty
              ? null
              : () {
                  if (s.isCarWash && s.cartVehicleNo.trim().length < 2) return toast(context, 'Enter the vehicle plate number', error: true);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const PayStep()));
                },
          child: const Text('Pays now'),
        ),
        if (!(s.isCarWash && cust == s.walkinCustomer)) ...[
        const SizedBox(height: 10),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(64)),
          onPressed: s.cart.isEmpty || !creditOk ? null : () => _credit(context, s),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Add to their account'),
            Text(creditText, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: creditOk ? AppColors.good : AppColors.bad)),
          ]),
        ),
        ],
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: s.cart.isEmpty ? null : () => _draft(context, s),
          icon: const Icon(Icons.edit_note),
          label: const Text('Save as draft (submit later in ERPNext)'),
        ),
      ]),
    );
  }

  Widget _sum(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(fontSize: 15, color: AppColors.muted))),
          Text(v, style: const TextStyle(fontSize: 15, color: AppColors.muted)),
        ]),
      );
}

class PayStep extends StatefulWidget {
  const PayStep({super.key});
  @override
  State<PayStep> createState() => _PayStepState();
}

class _PayStepState extends State<PayStep> {
  String? mode;
  final _received = TextEditingController();
  final _ref = TextEditingController();
  bool _busy = false, _showAll = false;

  String _type(AppState s, String m) {
    final row = (s.profile['modes'] as List? ?? []).cast<Map>().firstWhere((r) => r['mode'] == m, orElse: () => {});
    return (row['type'] ?? '').toString();
  }

  bool _isCheque(String m) {
    final l = m.toLowerCase();
    return l.contains('cheque') || l.contains('check') || l.contains('pdc');
  }

  bool _isCash(AppState s, String m) => !_isCheque(m) && (_type(s, m) == 'Cash' || m.toLowerCase().contains('cash'));

  /// Icon from the Mode of Payment type in ERPNext (Cash / Bank / Phone), cheque by name.
  IconData _icon(AppState s, String m) {
    final l = m.toLowerCase();
    if (_isCheque(m)) return Icons.receipt_long_outlined;
    if (l.contains('card') || l.contains('visa') || l.contains('mada')) return Icons.credit_card;
    return switch (_type(s, m)) {
      'Cash' => Icons.payments_outlined,
      'Bank' => Icons.account_balance_outlined,
      'Phone' => Icons.phone_iphone,
      _ => l.contains('tt') || l.contains('transfer') ? Icons.account_balance_outlined : Icons.payments_outlined,
    };
  }

  /// Cash first, then cards/transfers, then cheques; keeps the POS Profile order within each.
  List<String> _ordered(AppState s, List<String> modes) {
    int rank(String m) => _isCash(s, m) ? 0 : _isCheque(m) ? 2 : 1;
    final indexed = modes.asMap().entries.toList()..sort((a, b) => rank(a.value) != rank(b.value) ? rank(a.value) - rank(b.value) : a.key - b.key);
    return indexed.map((e) => e.value).toList();
  }

  Future<void> _confirm(AppState s, double due, double received) async {
    if (!await confirmSubmit(context, s, 'Paid now: ${s.money(received)} ${s.currency}.')) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final customer = s.cartCustomer!;
      final id = await s.saveInvoice(onCredit: false);
      final grand = (s.localDoc(id)?['grand'] as num?)?.toDouble() ?? due;
      await s.savePayment(
        customer: customer,
        mode: mode!,
        amount: grand,
        allocations: [
          {'ref': 'local:$id', 'amount': grand},
        ],
        referenceNo: _ref.text.trim(),
        visit: false, // the sale itself is the visit
      );
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => SaleDone(invoiceId: id, paidMode: mode, received: received, change: received > grand ? s.round(received - grand) : 0)),
        (r) => r.isFirst,
      );
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final modes = _ordered(s, (s.profile['modes'] as List? ?? []).map((m) => m['mode'].toString()).toList());
    mode ??= modes.isNotEmpty ? modes.first : null;
    // few modes: big cards in a row; many modes: tidy 2-column list, 4 shown first
    final many = modes.length > 3;
    var visible = many && !_showAll ? modes.take(4).toList() : modes;
    if (mode != null && !visible.contains(mode)) visible = [...visible.take(3), mode!];
    final hidden = modes.length - visible.length;
    final due = s.cartGrand;
    final cash = mode != null && _isCash(s, mode!);
    final received = cash ? (double.tryParse(_received.text.trim()) ?? due) : due;
    final change = s.round(received - due);
    final enough = !cash || received + 0.0005 >= due;
    final quick = <double>{due, ...[5.0, 10.0, 20.0, 50.0].where((v) => v > due)}.take(4).toList();

    return Scaffold(
      appBar: flowBar(context, s.customerName(s.cartCustomer)),
      body: Column(children: [
        const StepHeader(4),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Center(
              child: Column(children: [
                const Text('To pay', style: TextStyle(fontSize: 14, color: AppColors.muted)),
                Text.rich(TextSpan(children: [
                  TextSpan(text: s.money(due), style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                  TextSpan(text: ' ${s.currency}', style: const TextStyle(fontSize: 18, color: AppColors.muted)),
                ])),
              ]),
            ),
            const SizedBox(height: 16),
            const Text('How are they paying?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            if (!many)
              Row(
                children: modes
                    .map((m) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: _ModeCard(label: m, icon: _icon(s, m), selected: m == mode, onTap: () => setState(() => mode = m)),
                          ),
                        ))
                    .toList(),
              )
            else ...[
              GridView.count(
                crossAxisCount: MediaQuery.sizeOf(context).width > 600 ? 3 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.5,
                children: visible
                    .map((m) => _ModeTile(label: m, icon: _icon(s, m), selected: m == mode, onTap: () => setState(() => mode = m)))
                    .toList(),
              ),
              if (hidden > 0 || _showAll)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showAll = !_showAll),
                    icon: Icon(_showAll ? Icons.expand_less : Icons.expand_more),
                    label: Text(_showAll ? 'Show fewer' : '$hidden more ways to pay', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            if (cash)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Cash received', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _received,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                    decoration: InputDecoration(hintText: s.money(due), suffixText: s.currency),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: quick
                        .map((v) => Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52), padding: EdgeInsets.zero),
                                  onPressed: () => setState(() => _received.text = s.money(v)),
                                  child: Text(v == due ? 'Exact' : v.toStringAsFixed(0)),
                                ),
                              ),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(color: enough ? AppColors.goodBg : AppColors.badBg, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      Expanded(
                        child: Text(enough ? 'Give change' : 'Still to pay',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: enough ? const Color(0xFF065F46) : AppColors.bad)),
                      ),
                      Text(s.money(change.abs()), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: enough ? const Color(0xFF065F46) : AppColors.bad)),
                    ]),
                  ),
                ]),
              )
            else
              TextField(controller: _ref, decoration: InputDecoration(labelText: _isCheque(mode ?? '') ? 'Cheque number' : 'Transfer / card reference (optional)')),
            const SizedBox(height: 12),
            if (s.outstanding(s.cartCustomer!) > 0)
              Text('Old balance ${s.money(s.outstanding(s.cartCustomer!))} can be collected after this sale.',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          ]),
        ),
      ]),
      bottomNavigationBar: BottomActions(children: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.good),
          onPressed: _busy || mode == null || !enough ? null : () => _confirm(s, due, received),
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : Text('✓ Confirm ${s.money(due)} paid'),
        ),
      ]),
    );
  }
}

/// One payment mode in the 2-column list: icon + full name (up to 2 lines).
class _ModeTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _ModeTile({required this.label, required this.icon, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final fg = selected ? const Color(0xFF1D4ED8) : AppColors.ink;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.accentBg : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: selected ? AppColors.accent : AppColors.line, width: selected ? 3 : 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              Icon(icon, size: 22, color: fg),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w700, color: fg),
                ),
              ),
              if (selected) Icon(Icons.check_circle, size: 20, color: fg),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _ModeCard({required this.label, required this.icon, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? AppColors.accentBg : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: selected ? AppColors.accent : AppColors.line, width: selected ? 3 : 2),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: SizedBox(
              height: 84,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 26, color: selected ? const Color(0xFF1D4ED8) : AppColors.ink),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: selected ? const Color(0xFF1D4ED8) : AppColors.ink)),
                ),
              ]),
            ),
          ),
        ),
      );
}

// ============================================================ Sale complete
class SaleDone extends StatefulWidget {
  final String invoiceId;
  final String? paidMode;
  final double received, change;
  const SaleDone({super.key, required this.invoiceId, this.paidMode, this.received = 0, this.change = 0});
  @override
  State<SaleDone> createState() => _SaleDoneState();
}

class _SaleDoneState extends State<SaleDone> {
  String _print = 'idle'; // idle | printing | printed | failed | off
  String? _printError;

  @override
  void initState() {
    super.initState();
    if (PrinterService.autoPrint && (PrinterService.isSetUp || PrinterService.preview)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _waitForNumberThenPrint());
    } else {
      _print = PrinterService.isSetUp || PrinterService.preview ? 'idle' : 'off';
    }
  }

  /// Auto-print: wait up to 12 s for the sync so the receipt carries the
  /// ERPNext invoice number; offline it prints straight away with the phone number.
  Future<void> _waitForNumberThenPrint() async {
    final s = context.read<AppState>();
    setState(() => _print = 'printing');
    for (var i = 0; i < 24; i++) {
      final d = s.localDoc(widget.invoiceId);
      if (d == null || (d['name'] ?? '').toString().isNotEmpty || d['status'] == 'error') break;
      if (i > 2 && !s.syncing && !s.isLive) break; // no signal: don't keep the customer waiting
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
    }
    if (mounted) await _doPrint();
  }

  /// [what]: null = the after-sale choice from printer settings, 'invoice' or 'delivery'.
  Future<void> _doPrint({int? copies, String? what}) async {
    final s = context.read<AppState>();
    final doc = s.localDoc(widget.invoiceId);
    if (doc == null) return;
    setState(() => _print = 'printing');
    try {
      final ok = await printWithPreview(context, invoiceDocs(s, doc, what: what), copies: copies);
      if (mounted) setState(() => _print = ok ? 'printed' : (PrinterService.isSetUp || PrinterService.preview ? 'idle' : 'off'));
    } catch (e) {
      if (mounted) {
        setState(() {
          _print = 'failed';
          _printError = e.toString();
        });
      }
    }
  }

  Future<void> _send(AppState s, Map<String, dynamic> doc) async {
    final phone = (s.customer(doc['customer'])?['mobile_no'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
    final lines = (doc['lines'] as List).map((e) => Map<String, dynamic>.from(e as Map));
    final text = StringBuffer()
      ..writeln(s.company)
      ..writeln('Invoice for ${s.customerName(doc['customer'])} · ${doc['date']}')
      ..writeln((doc['name'] ?? '').toString().isNotEmpty ? 'Invoice no: ${doc['name']}' : '')
      ..writeln();
    for (final l in lines) {
      text.writeln('${l['item_name']}  ${(l['qty'] as num).toStringAsFixed(0)} x ${s.money(l['rate'] as num)} = ${s.money(l['amount'] as num)}');
    }
    text
      ..writeln()
      ..writeln('Total: ${s.money(doc['grand'] as num)} ${s.currency}')
      ..writeln('Thank you · شكراً لتعاملكم معنا');
    final uri = Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(text.toString())}');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
      toast(context, 'WhatsApp is not available on this device', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final doc = s.localDoc(widget.invoiceId);
    if (doc == null) return const Scaffold(body: Center(child: Text('Invoice not found')));
    final next = s.nextStop;
    final paid = widget.paidMode != null;
    final (pTitle, pSub) = switch (_print) {
      'printing' => ('Printing…', PrinterService.name),
      'printed' => ('Printed ✓', '${PrinterService.name} · ${PrinterService.copies} ${PrinterService.copies == 1 ? 'copy' : 'copies'}'),
      'failed' => ('Not printed', _printError ?? 'Check the printer'),
      'off' => ('No printer set up', 'Menu › Printer'),
      _ => ('Print invoice or delivery note', PrinterService.name),
    };

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 40, 24, 16), children: [
          Center(
            child: Container(
              width: 104,
              height: 104,
              decoration: const BoxDecoration(color: AppColors.goodBg, shape: BoxShape.circle),
              child: const Icon(Icons.check_rounded, size: 64, color: AppColors.good),
            ),
          ),
          const SizedBox(height: 16),
          Text(doc['draft'] == true ? 'Draft saved' : 'Sale complete', textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(style: const TextStyle(fontSize: 16, color: AppColors.muted, height: 1.5), children: [
              TextSpan(text: doc['draft'] == true ? 'Draft invoice for ${s.customerName(doc['customer'])}: ' : '${s.customerName(doc['customer'])} ${paid ? 'paid' : 'owes'} '),
              TextSpan(text: '${s.money(doc['grand'] as num)} ${s.currency}', style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700)),
              TextSpan(text: doc['draft'] == true ? ' — submit it in ERPNext.' : paid ? ' by ${widget.paidMode}.' : ' (added to their account).'),
              if (widget.change > 0) TextSpan(text: '\nChange given: ${s.money(widget.change)}'),
            ]),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          ErpNumber(widget.invoiceId, label: doc['draft'] == true ? 'Draft no' : 'Invoice no'),
          const SizedBox(height: 20),
          _actionCard(
            icon: Icons.print_outlined,
            title: pTitle,
            subtitle: pSub,
            titleColor: _print == 'failed' ? AppColors.bad : AppColors.ink,
            button: _print == 'printing'
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                : PopupMenuButton<String>(
                    enabled: _print != 'off',
                    tooltip: 'Print',
                    onSelected: (v) => _doPrint(copies: 1, what: v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'invoice', child: Text('Print invoice')),
                      PopupMenuItem(value: 'delivery', child: Text('Print delivery note')),
                      PopupMenuItem(value: 'both', child: Text('Print both')),
                    ],
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(border: Border.all(color: AppColors.line, width: 2), borderRadius: BorderRadius.circular(16)),
                      alignment: Alignment.center,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(_print == 'printed' ? 'Print again' : _print == 'failed' ? 'Try again' : 'Print',
                            style: TextStyle(fontWeight: FontWeight.w700, color: _print == 'off' ? AppColors.muted : AppColors.ink)),
                        const Icon(Icons.arrow_drop_down),
                      ]),
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          _actionCard(
            icon: Icons.chat_outlined,
            title: 'Send receipt',
            subtitle: 'WhatsApp ${s.customer(doc['customer'])?['mobile_no'] ?? ''}',
            button: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 14)),
              onPressed: () => _send(s, doc),
              child: const Text('Send'),
            ),
          ),
          const SizedBox(height: 12),
          const Text('Saved on the phone · goes to ERPNext automatically', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)),
        ]),
      ),
      bottomNavigationBar: BottomActions(children: [
        if (next != null)
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(68)),
            onPressed: () {
              s.clearCart();
              s.selectCustomer(next['name']);
              Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const ItemsStep()));
            },
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Next customer →'),
              Text(next['customer_name'] ?? next['name'], style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ]),
          ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: () => Navigator.pop(context),
          child: const Text('Back to home', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  Widget _actionCard({required IconData icon, required String title, required String subtitle, required Widget button, Color titleColor = AppColors.ink}) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: AppColors.ink),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: titleColor)),
              Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            ]),
          ),
          button,
        ]),
      );
}


/// "Submit this invoice?" before a sale is saved as a submitted invoice.
Future<bool> confirmSubmit(BuildContext context, AppState s, String how) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.receipt_long_outlined, color: AppColors.accent, size: 32),
      title: const Text('Submit this invoice?'),
      content: Text(
        '${s.customerName(s.cartCustomer)}\n'
        '${s.cart.length} items · ${s.money(s.cartGrand)} ${s.currency}\n\n'
        '$how\nOnce submitted it can only be changed in ERPNext.',
        style: const TextStyle(fontSize: 15, height: 1.4),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(110, 48)), onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit')),
      ],
    ),
  );
  return ok == true;
}
