import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'widgets.dart';

List<String> _modes(AppState s) => (s.profile['modes'] as List? ?? []).map((m) => m['mode'].toString()).toList();

double _num(String t) => double.tryParse(t.trim().replaceAll(',', '')) ?? 0;

/// Shown instead of the app until the signed-in user has an open
/// POS Opening Entry for this van.
class OpenShiftScreen extends StatefulWidget {
  const OpenShiftScreen({super.key});
  @override
  State<OpenShiftScreen> createState() => _OpenShiftScreenState();
}

class _OpenShiftScreenState extends State<OpenShiftScreen> {
  final Map<String, TextEditingController> _ctrl = {};
  bool _busy = false;
  String? _error;

  TextEditingController _c(String mode) => _ctrl.putIfAbsent(mode, () => TextEditingController(text: '0'));

  Future<void> _open(AppState s) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await s.openShift({for (final m in _modes(s)) m: _num(_c(m).text)});
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final modes = _modes(s);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(children: [
              Expanded(child: Text('Hi ${s.user}', style: const TextStyle(fontSize: 14, color: AppColors.muted))),
              TextButton(
                onPressed: () async {
                  try {
                    await s.signOut();
                  } catch (e) {
                    if (context.mounted) toast(context, e.toString(), error: true);
                  }
                },
                child: const Text('Sign out'),
              ),
            ]),
            const SizedBox(height: 8),
            const Text('Open shift', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Creates a POS Opening Entry in ERPNext for ${s.posProfile} · ${s.warehouse}.', style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 20),
            const Text('Opening amount in the van', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: modes
                    .map((m) => Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: Row(children: [
                            Expanded(child: Text(m, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                            SizedBox(
                              width: 140,
                              child: TextField(
                                controller: _c(m),
                                textAlign: TextAlign.right,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: InputDecoration(suffixText: ' ${s.currency}', isDense: true),
                              ),
                            ),
                          ]),
                        ))
                    .toList(),
              ),
            ),
            const SizedBox(height: 8),
            const Text('Usually only cash (the change float) has an opening amount.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 24),
            if (_error != null) ...[
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 12),
            ],
            FilledButton.icon(
              onPressed: _busy ? null : () => _open(s),
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.play_arrow),
              label: const Text('Open shift'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: s.syncing ? null : s.sync,
              child: const Text('Already opened on another device? Refresh'),
            ),
          ],
        ),
      ),
    );
  }
}

/// End of day: counts per payment mode → POS Closing Entry.
class CloseShiftScreen extends StatefulWidget {
  const CloseShiftScreen({super.key});
  @override
  State<CloseShiftScreen> createState() => _CloseShiftScreenState();
}

class _CloseShiftScreenState extends State<CloseShiftScreen> {
  late Future<Map<String, dynamic>> _summary;
  final Map<String, TextEditingController> _ctrl = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _summary = context.read<AppState>().shiftSummary();
  }

  Future<void> _close(AppState s, List<Map<String, dynamic>> modes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Close shift?'),
        content: const Text('Creates the POS Closing Entry in ERPNext. You will need to open a new shift to sell again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Close shift')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final res = await s.closeShift({for (final m in modes) m['mode'] as String: _num(_ctrl[m['mode']]!.text)});
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(res['status'] == 'Submitted' ? 'Shift closed' : 'Saved as draft'),
          content: Text(res['status'] == 'Submitted'
              ? 'POS Closing Entry ${res['closing_entry']} submitted.'
              : 'POS Closing Entry ${res['closing_entry']} was saved as a draft for the accounts team.\n\n${res['error'] ?? ''}'),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Close shift')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _summary,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(snap.error.toString(), textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: () => setState(() => _summary = s.shiftSummary()), child: const Text('Try again')),
                ]),
              ),
            );
          }
          final sum = snap.data!;
          final modes = (sum['modes'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          for (final m in modes) {
            _ctrl.putIfAbsent(m['mode'], () => TextEditingController(text: s.money(m['expected'] as num)));
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Shift ${sum['shift']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('Since ${sum['start'].toString().split('.').first}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: Stat('Invoices', '${sum['invoice_count']}', 'submitted')),
                    Expanded(child: Stat('Sales', s.money(sum['sales_total'] as num), s.currency)),
                    Expanded(child: Stat('Collected', s.money(sum['collected_total'] as num), s.currency)),
                  ]),
                  const SizedBox(height: 8),
                  Text('On credit ${s.money(sum['credit_total'] as num)} ${s.currency}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Count the money in the van', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ...modes.map((m) {
              final expected = (m['expected'] as num).toDouble();
              return StatefulBuilder(builder: (context, setRow) {
                final diff = s.round(_num(_ctrl[m['mode']]!.text) - expected);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(m['mode'], style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                          SizedBox(
                            width: 130,
                            child: TextField(
                              controller: _ctrl[m['mode']],
                              textAlign: TextAlign.right,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Counted', isDense: true),
                              onChanged: (_) => setRow(() {}),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 6),
                        Text('Opening ${s.money(m['opening'] as num)} + received ${s.money(m['received'] as num)} = expected ${s.money(expected)}',
                            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                        if (diff.abs() >= 0.0005)
                          Text('Difference ${diff > 0 ? '+' : ''}${s.money(diff)}',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: diff < 0 ? AppColors.warn : AppColors.good)),
                      ]),
                    ),
                  ),
                );
              });
            }),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : () => _close(s, modes),
              child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Close shift'),
            ),
          ]);
        },
      ),
    );
  }
}
