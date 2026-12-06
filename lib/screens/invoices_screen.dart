import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../services/printer.dart';
import '../state/app_state.dart';
import 'invoice_screen.dart';
import 'widgets.dart';

/// All invoices: made on this phone ("Van") and made in ERPNext ("ERPNext"),
/// with their current ERPNext status and any change made in ERPNext.
class InvoicesScreen extends StatefulWidget {
  final String initialFilter; // all | van | erpnext | changed
  const InvoicesScreen({super.key, this.initialFilter = 'all'});
  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  late String filter = widget.initialFilter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<AppState>().markNoticesSeen());
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final changedNames = s.notices.map((n) => n['invoice']).toSet();
    final all = s.allInvoices;
    final shown = all.where((d) {
      return switch (filter) {
        'van' => d['source'] == 'van',
        'erpnext' => d['source'] == 'erpnext',
        'changed' => d['changed_note'] != null || changedNames.contains(d['name']),
        _ => true,
      };
    }).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Invoices', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: RefreshIndicator(
        onRefresh: s.sync,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (s.notices.isNotEmpty) ...[
            const Text('LATEST CHANGES IN ERPNEXT', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted, letterSpacing: .5)),
            const SizedBox(height: 8),
            ...s.notices.reversed.take(5).map((n) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.accentBg, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      const Icon(Icons.sync_alt, color: AppColors.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(n['text'], style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${n['invoice']} · ${s.customerName(n['customer'])}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                        ]),
                      ),
                    ]),
                  ),
                )),
            const SizedBox(height: 8),
          ],
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [('all', 'All'), ('van', 'From van'), ('erpnext', 'From ERPNext'), ('changed', 'Changed')]
                  .map((f) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(f.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                          selected: filter == f.$1,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => filter = f.$1),
                        ),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No invoices here', style: TextStyle(color: AppColors.muted)))),
          ...shown.map((d) => _row(context, s, d)),
        ]),
      ),
    );
  }

  Widget _row(BuildContext context, AppState s, Map<String, dynamic> d) {
    final st = s.invoiceStatus(d);
    final when = DateTime.tryParse((d['created'] ?? '').toString());
    final number = (d['name'] ?? '').toString().isNotEmpty ? d['name'].toString() : 'Not in ERPNext yet';
    final cancelled = d['erp_status'] == 'Cancelled';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _details(context, s, d),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(s.customerName(d['customer']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                Text(s.money(d['grand'] as num),
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, decoration: cancelled ? TextDecoration.lineThrough : null)),
              ]),
              const SizedBox(height: 4),
              Text('$number · ${when == null ? d['date'] : DateFormat('d MMM, HH:mm').format(when)}',
                  style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                StatusChip(st.label, st.kind),
                StatusChip(d['source'] == 'van' ? 'From van' : 'From ERPNext', d['source'] == 'van' ? 'neutral' : 'warn'),
              ]),
              if (d['changed_note'] != null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  const Icon(Icons.info_outline, size: 16, color: AppColors.accent),
                  const SizedBox(width: 6),
                  Expanded(child: Text(d['changed_note'], style: const TextStyle(fontSize: 13, color: AppColors.accent, fontWeight: FontWeight.w600))),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _print(BuildContext context, AppState s, Map<String, dynamic> d, {required bool delivery}) async {
    Navigator.pop(context);
    try {
      delivery ? await PrinterService.printDeliveryNote(s, d, copies: 1) : await PrinterService.printInvoice(s, d, copies: 1);
      if (context.mounted) toast(context, delivery ? 'Delivery note printed' : 'Invoice printed');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  void _details(BuildContext context, AppState s, Map<String, dynamic> d) {
    final lines = (d['lines'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final cancelled = d['erp_status'] == 'Cancelled';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Text(s.customerName(d['customer']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text((d['name'] ?? 'Not in ERPNext yet').toString(), style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 12),
            ...lines.map((l) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    ItemPicture(item: s.item(l['item_code'].toString()) ?? l, width: 44, height: 44, radius: BorderRadius.circular(10)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('${l['item_name'] ?? l['item_code']}\n${(l['qty'] as num).toStringAsFixed(0)} × ${s.money(l['rate'] as num)}',
                          style: const TextStyle(fontSize: 14)),
                    ),
                    Text(s.money(l['amount'] as num), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                )),
            const Divider(),
            Row(children: [
              const Expanded(child: Text('Total', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              Text('${s.money(d['grand'] as num)} ${s.currency}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ]),
            if (d['outstanding'] != null)
              Text('Still to pay ${s.money(d['outstanding'] as num)}', textAlign: TextAlign.right, style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 16),
            if (cancelled)
              const FilledButton(onPressed: null, child: Text('Cancelled — cannot print'))
            else
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _print(context, s, d, delivery: false),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Invoice'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _print(context, s, d, delivery: true),
                    icon: const Icon(Icons.local_shipping_outlined),
                    label: const Text('Delivery note'),
                  ),
                ),
              ]),
          ]),
        ),
      ),
    );
  }
}
