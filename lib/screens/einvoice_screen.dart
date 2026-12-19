import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'widgets.dart';

/// E-invoice status of one van invoice / return with Send and Refresh.
/// Reads the phone's copy live, so it updates as soon as ERPNext answers.
class EinvoicePanel extends StatefulWidget {
  final Map<String, dynamic> doc;
  const EinvoicePanel(this.doc, {super.key});
  @override
  State<EinvoicePanel> createState() => _EinvoicePanelState();
}

class _EinvoicePanelState extends State<EinvoicePanel> {
  bool busy = false;

  Future<void> _run(Future<String> Function() job) async {
    setState(() => busy = true);
    try {
      final msg = await job();
      if (mounted) toast(context, msg);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.einvoiceOn) return const SizedBox.shrink();
    final d = s.localDoc((widget.doc['localId'] ?? '').toString()) ?? widget.doc;
    final st = s.einvoiceStatus(d);
    final id = (d['einv_document_id'] ?? '').toString();
    final synced = d['status'] == 'synced' && (d['name'] ?? '').toString().isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFF8FAFC), border: Border.all(color: AppColors.line), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.verified_outlined, size: 20, color: AppColors.accent),
          const SizedBox(width: 8),
          const Expanded(child: Text('UAE e-invoice', style: TextStyle(fontWeight: FontWeight.w800))),
          StatusChip(st.label.replaceFirst('E-invoice ', ''), st.kind),
        ]),
        if (id.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: SelectableText('Document ID: $id', style: const TextStyle(fontSize: 13))),
        if ((d['einv_reporting'] ?? '').toString().isNotEmpty)
          Text('FTA reporting: ${d['einv_reporting']}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        if (!synced) const Text('Can be sent once the invoice is in ERPNext.', style: TextStyle(fontSize: 13, color: AppColors.muted)),
        if (d['einv_status'] == 'Rejected')
          const Text('Rejected by the ASP — the office must fix the customer / invoice data in ERPNext, then send again.',
              style: TextStyle(fontSize: 13, color: AppColors.bad)),
        if (synced) ...[
          const SizedBox(height: 10),
          Row(children: [
            if (s.einvoiceCanSend(d)) ...[
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : () => _run(() => s.sendEinvoice(d)),
                  icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
                  label: Text(d['einv_status'] == null || d['einv_status'] == 'Not sent' ? 'Send e-invoice' : 'Send again'),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                          await s.refreshEinvoices([d]);
                          return s.einvoiceStatus(s.localDoc(d['localId'].toString()) ?? d).label;
                        }),
                icon: const Icon(Icons.refresh),
                label: const Text('Status'),
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}

/// ⋮ › E-invoices: every van invoice / return with its e-invoice status,
/// filters, "Send all unsent" and "Refresh status".
class EinvoiceScreen extends StatefulWidget {
  const EinvoiceScreen({super.key});
  @override
  State<EinvoiceScreen> createState() => _EinvoiceScreenState();
}

class _EinvoiceScreenState extends State<EinvoiceScreen> {
  String filter = 'todo'; // todo | sent | reported | all
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh(quiet: true));
  }

  Future<void> _refresh({bool quiet = false}) async {
    final s = context.read<AppState>();
    if (!s.einvoiceOn) return;
    setState(() => busy = true);
    try {
      await s.refreshEinvoices();
    } catch (e) {
      if (mounted && !quiet) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _sendAll(AppState s, int n) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Send $n e-invoices?'),
        content: const Text('Each one goes to the ASP now. Needs signal; this can take a little while.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => busy = true);
    try {
      final (sent, failed) = await s.sendAllEinvoices();
      if (mounted) toast(context, '$sent sent${failed > 0 ? ' · $failed not sent — open them to see why' : ''}', error: failed > 0);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final all = s.einvoiceDocs;
    bool todo(Map<String, dynamic> d) => s.einvoiceCanSend(d) || d['einv_status'] == 'Rejected';
    final shown = all.where((d) => switch (filter) {
          'todo' => todo(d),
          'sent' => d['einv_status'] == 'Sent',
          'reported' => d['einv_status'] == 'Reported',
          _ => true,
        }).toList();
    final unsent = all.where(s.einvoiceCanSend).length;
    final count = {
      'todo': all.where(todo).length,
      'sent': all.where((d) => d['einv_status'] == 'Sent').length,
      'reported': all.where((d) => d['einv_status'] == 'Reported').length,
      'all': all.length,
    };

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('E-invoices', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text(s.einvoiceOn ? 'Mode: ${s.einvoiceMode}' : 'Off for this van', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        actions: [IconButton(tooltip: 'Refresh status', onPressed: busy ? null : _refresh, icon: const Icon(Icons.refresh))],
      ),
      body: !s.einvoiceOn
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                  'E-invoicing is off for this van. The office switches it on in ERPNext: e-invoicing enabled on the Company (einvoice_erpgulf app) and "Van E-Invoice" on the POS Profile.',
                  style: TextStyle(fontSize: 15)),
            )
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                if (busy) const LinearProgressIndicator(),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (k, l) in [('todo', 'To send'), ('sent', 'Sent'), ('reported', 'Reported'), ('all', 'All')])
                    ChoiceChip(label: Text('$l (${count[k]})'), selected: filter == k, onSelected: (_) => setState(() => filter = k)),
                ]),
                const SizedBox(height: 12),
                if (shown.isEmpty)
                  const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nothing here', style: TextStyle(color: AppColors.muted)))),
                for (final d in shown) _row(s, d),
                const SizedBox(height: 80),
              ]),
            ),
      bottomNavigationBar: s.einvoiceOn && unsent > 0
          ? BottomActions(children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                onPressed: busy ? null : () => _sendAll(s, unsent),
                icon: const Icon(Icons.send),
                label: Text('Send all unsent ($unsent)'),
              ),
            ])
          : null,
    );
  }

  Widget _row(AppState s, Map<String, dynamic> d) {
    final st = s.einvoiceStatus(d);
    final when = DateTime.tryParse('${d['created']}');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(s.customerName(d['customer']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          Text('${d['kind'] == 'return' ? '−' : ''}${s.money(d['grand'] as num)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ]),
        Text('${d['kind'] == 'return' ? 'Credit note' : 'Invoice'} ${d['name']} · ${when == null ? d['date'] : DateFormat('d MMM, HH:mm').format(when)}',
            style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        const SizedBox(height: 6),
        Align(alignment: Alignment.centerLeft, child: StatusChip(st.label, st.kind)),
        EinvoicePanelCompact(d),
      ]),
    );
  }
}

/// Just the Send button for a row (the full panel is in the invoice details).
class EinvoicePanelCompact extends StatefulWidget {
  final Map<String, dynamic> doc;
  const EinvoicePanelCompact(this.doc, {super.key});
  @override
  State<EinvoicePanelCompact> createState() => _EinvoicePanelCompactState();
}

class _EinvoicePanelCompactState extends State<EinvoicePanelCompact> {
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final d = widget.doc;
    if (!s.einvoiceCanSend(d)) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerRight,
      child: TextButton.icon(
        onPressed: busy
            ? null
            : () async {
                setState(() => busy = true);
                try {
                  final msg = await s.sendEinvoice(d);
                  if (context.mounted) toast(context, msg);
                } catch (e) {
                  if (context.mounted) toast(context, e.toString(), error: true);
                } finally {
                  if (mounted) setState(() => busy = false);
                }
              },
        icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send, size: 18),
        label: const Text('Send'),
      ),
    );
  }
}
