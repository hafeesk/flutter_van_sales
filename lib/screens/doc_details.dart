import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'einvoice_screen.dart';
import 'invoice_screen.dart';
import 'print_preview.dart';
import 'widgets.dart';

String _when(Map<String, dynamic> d) {
  final t = DateTime.tryParse((d['created'] ?? '').toString());
  return t == null ? (d['date'] ?? '').toString() : DateFormat('d MMM yyyy, HH:mm').format(t);
}

Future<void> _printDocs(BuildContext sheet, List<PrintDoc> docs, String done) async {
  final ctx = Navigator.of(sheet).context;
  Navigator.pop(sheet);
  try {
    final ok = await printWithPreview(ctx, docs, copies: 1);
    if (ok && ctx.mounted) toast(ctx, done);
  } catch (e) {
    if (ctx.mounted) toast(ctx, e.toString(), error: true);
  }
}

Widget _sheet(BuildContext context, List<Widget> children) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: children),
      ),
    );

Widget _row(String label, String value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 14, color: AppColors.muted))),
        Text(value, style: TextStyle(fontSize: bold ? 18 : 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
      ]),
    );

/// Invoice: items, totals, status and Print invoice / delivery note.
void showInvoiceDetails(BuildContext context, Map<String, dynamic> d) {
  final s = context.read<AppState>();
  final lines = (d['lines'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  final voided = AppState.isVoid(d);
  final st = s.invoiceStatus(d);
  String q(num v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2);
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => _sheet(context, [
      Row(children: [
        Expanded(child: Text(s.customerName(d['customer']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
        StatusChip(st.label, st.kind),
      ]),
      Text('${d['name'] ?? 'Not in ERPNext yet'} · ${_when(d)}', style: const TextStyle(color: AppColors.muted)),
      const SizedBox(height: 12),
      Text('${lines.length} items', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
      const SizedBox(height: 6),
      ...lines.map((l) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              ItemPicture(item: s.item(l['item_code'].toString()) ?? l, width: 44, height: 44, radius: BorderRadius.circular(10)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text((l['item_name'] ?? l['item_code']).toString(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  Text('${q(l['qty'] as num)} × ${s.money(l['rate'] as num)}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                ]),
              ),
              Text(s.money(l['amount'] as num), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          )),
      const Divider(),
      _row('Net', s.money(d['net'] as num)),
      _row('VAT', s.money(d['tax'] as num)),
      _row('Total ${s.currency}', s.money(d['grand'] as num), bold: true),
      if (d['outstanding'] != null && (d['outstanding'] as num) > 0) _row('Still to pay', s.money(d['outstanding'] as num)),
      _row('Sale type', d['on_credit'] == true ? 'Credit' : 'Paid'),
      if ((d['vehicle_no'] ?? '').toString().isNotEmpty)
        _row('Vehicle', [d['vehicle_no'], d['vehicle_type'], d['washer']].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
      if (d['source'] != 'erpnext' && d['draft'] != true && !voided) EinvoicePanel(d),
      const SizedBox(height: 16),
      if (d['draft'] == true && !voided) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(12)),
          child: const Text('Draft — not submitted. No stock has moved and no payment is linked. Submit it to make it a real sale (added to the customer\'s account).',
              style: TextStyle(fontSize: 13)),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.good),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: sheet,
              builder: (ctx) => AlertDialog(
                title: const Text('Submit this invoice?'),
                content: Text('${s.customerName(d['customer'])} · ${s.money(d['grand'] as num)} ${s.currency}\n\nStock leaves the van and the amount goes on the customer\'s account. This can\'t be undone from the app.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
                  FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit')),
                ],
              ),
            );
            if (ok != true) return;
            final ctx = Navigator.of(sheet).context;
            if (sheet.mounted) Navigator.pop(sheet);
            try {
              final msg = await s.submitDraft(d);
              if (ctx.mounted) toast(ctx, msg);
            } catch (e) {
              if (ctx.mounted) toast(ctx, 'Could not submit: $e', error: true);
            }
          },
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('Submit invoice'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () {
            final nav = Navigator.of(sheet);
            nav.pop();
            s.editDraft(d);
            nav.push(MaterialPageRoute(builder: (_) => const ItemsStep()));
          },
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit items / quantities'),
        ),
        const SizedBox(height: 10),
      ],
      if (voided)
        FilledButton(onPressed: null, child: Text('${d['erp_status']} — cannot print'))
      else
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _printDocs(sheet, invoiceDocs(s, d, what: 'invoice'), 'Invoice printed'),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Invoice'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _printDocs(sheet, invoiceDocs(s, d, what: 'delivery'), 'Delivery note printed'),
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Delivery note'),
            ),
          ),
        ]),
    ]),
  );
}

/// Payment: amount, how paid, which invoices it paid, and Print receipt.
void showPaymentDetails(BuildContext context, Map<String, dynamic> d) {
  final s = context.read<AppState>();
  final allocs = (d['allocations'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  final applied = allocs.fold<double>(0, (a, e) => a + ((e['amount'] ?? 0) as num).toDouble());
  final amount = (d['amount'] as num).toDouble();
  final voided = AppState.isVoid(d);
  final st = voided
      ? (label: d['erp_status'].toString(), kind: 'bad')
      : d['status'] == 'synced'
          ? (label: 'In ERPNext', kind: 'good')
          : d['status'] == 'error'
              ? (label: 'Refused by ERPNext', kind: 'bad')
              : (label: 'Waiting to sync', kind: 'warn');
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => _sheet(context, [
      Row(children: [
        Expanded(child: Text(s.customerName(d['customer']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
        StatusChip(st.label, st.kind),
      ]),
      Text('${d['name'] ?? 'Not in ERPNext yet'} · ${_when(d)}', style: const TextStyle(color: AppColors.muted)),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.goodBg, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          const Icon(Icons.payments_outlined, color: AppColors.good),
          const SizedBox(width: 10),
          const Expanded(child: Text('Received', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          Text('${s.money(amount)} ${s.currency}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        ]),
      ),
      const SizedBox(height: 10),
      _row('Paid by', (d['mode'] ?? '').toString()),
      if ((d['reference_no'] ?? '').toString().isNotEmpty) _row('Reference', d['reference_no'].toString()),
      const SizedBox(height: 8),
      Text(allocs.isEmpty ? 'Kept on account (no invoice)' : 'Paid these invoices', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
      ...allocs.map((a) => _row((a['label'] ?? a['ref']).toString(), s.money((a['amount'] ?? 0) as num))),
      if (allocs.isNotEmpty && amount - applied > 0.0005) _row('On account', s.money(amount - applied)),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: voided ? null : () => _printDocs(sheet, paymentDocs(s, d), 'Receipt printed'),
        icon: const Icon(Icons.print_outlined),
        label: Text(voided ? '${d['erp_status']} — cannot print' : 'Print receipt'),
      ),
    ]),
  );
}

/// Opens the right details sheet for a My reports row (fetches from ERPNext if needed).
Future<void> openReportRow(BuildContext context, Map<String, dynamic> row) async {
  final s = context.read<AppState>();
  Map<String, dynamic>? d;
  try {
    d = await s.docForRow(row);
  } catch (e) {
    if (context.mounted) toast(context, 'Could not open it: needs signal', error: true);
    return;
  }
  if (!context.mounted) return;
  if (d == null) return toast(context, 'Not found on this phone', error: true);
  if (d['kind'] == 'payment') {
    showPaymentDetails(context, d);
  } else {
    showInvoiceDetails(context, d);
  }
}
