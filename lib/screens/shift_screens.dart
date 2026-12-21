import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'stock_ops_screens.dart';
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
                  await confirmSignOut(context);
                },
                child: const Text('Sign out'),
              ),
            ]),
            const SizedBox(height: 8),
            const Text('Open shift', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('Creates a POS Opening Entry in ERPNext for ${s.posProfile} · ${s.warehouse}. Works without signal too — it is sent when you are back online.', style: const TextStyle(color: AppColors.muted)),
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
  Widget _check(bool done, String title, String sub) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          CircleAvatar(radius: 16, backgroundColor: done ? AppColors.good : AppColors.accent, child: const Text('✓', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Text(sub, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            ]),
          ),
        ]),
      );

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
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), onPressed: () => Navigator.pop(context, true), child: const Text('Close shift')),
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
          title: Text(switch (res['status']) {
            'Submitted' => 'Shift closed',
            'Queued' => 'Shift closed on this phone',
            _ => 'Saved as draft',
          }),
          content: Text(switch (res['status']) {
            'Submitted' => 'POS Closing Entry ${res['closing_entry']} submitted.',
            'Queued' => 'No signal right now. The closing report is saved on the phone and goes to ERPNext automatically when you are back online.',
            _ => 'POS Closing Entry ${res['closing_entry']} was saved as a draft for the accounts team.\n\n${res['error'] ?? ''}',
          }),
          actions: [FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), onPressed: () => Navigator.pop(context), child: const Text('OK'))],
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
      appBar: AppBar(title: const Text('End my day', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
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
            Text.rich(
              TextSpan(style: const TextStyle(fontSize: 16, color: Color(0xFF334155), height: 1.5), children: [
                const TextSpan(text: 'You sold '),
                TextSpan(text: '${s.money(sum['sales_total'] as num)} ${s.currency}', style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700)),
                TextSpan(text: ' in ${sum['invoice_count']} invoices this shift. Let\'s check the money, then close your shift.'),
              ]),
            ),
            if ((sum['return_count'] ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Includes ${sum['return_count']} returns of ${s.money(sum['returns_total'] as num)} ${s.currency}.',
                    style: const TextStyle(fontSize: 14, color: AppColors.muted)),
              ),
            const SizedBox(height: 12),
            if (!s.isCarWash)
            s.stockDocsToday('stock_count').isNotEmpty
                ? _check(true, 'Van stock counted', 'Variance ${s.money((s.stockDocsToday('stock_count').first['variance_value'] ?? 0) as num)} ${s.currency}')
                : Material(
                    color: AppColors.accentBg,
                    borderRadius: BorderRadius.circular(18),
                    child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      leading: const Icon(Icons.fact_check_outlined, color: AppColors.accent),
                      title: const Text('Count van stock', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Check what is left on the van before closing'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StockCountScreen())),
                    ),
                  ),
            const SizedBox(height: 12),
            sum['online'] == true
                ? _check(true, 'Everything is saved', 'All sales and payments are in ERPNext')
                : Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(18)),
                    child: Row(children: [
                      const Icon(Icons.cloud_off, color: AppColors.warn),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('No signal — totals from this phone', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF78350F))),
                          Text(
                            s.queueLength > 0
                                ? '${s.queueLength} not sent yet. You can still close; everything goes to ERPNext when online.'
                                : 'You can still close; ERPNext gets the closing report when online.',
                            style: const TextStyle(fontSize: 13, color: Color(0xFF92400E)),
                          ),
                        ]),
                      ),
                    ]),
                  ),
            const SizedBox(height: 12),
            ...modes.map((m) {
              final expected = (m['expected'] as num).toDouble();
              return StatefulBuilder(builder: (context, setRow) {
                final counted = _num(_ctrl[m['mode']]!.text);
                final diff = s.round(counted - expected);
                final ok = diff.abs() < 0.0005;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: ok ? Colors.white : AppColors.accent, width: 3),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('Count ${m['mode'].toString().toLowerCase()}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text.rich(TextSpan(style: const TextStyle(fontSize: 14, color: AppColors.muted), children: [
                        const TextSpan(text: 'You should have '),
                        TextSpan(text: s.money(expected), style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w700)),
                        TextSpan(text: ' (${s.money(m['opening'] as num)} start + ${s.money(m['received'] as num)} collected)'),
                      ])),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _ctrl[m['mode']],
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                        decoration: InputDecoration(suffixText: s.currency),
                        onChanged: (_) => setRow(() {}),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(color: ok ? AppColors.goodBg : AppColors.warnBg, borderRadius: BorderRadius.circular(12)),
                        child: Row(children: [
                          Expanded(
                            child: Text(ok ? 'Exactly right ✓' : diff < 0 ? 'Short by' : 'Extra',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ok ? const Color(0xFF065F46) : const Color(0xFF78350F))),
                          ),
                          if (!ok) Text(s.money(diff.abs()), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF78350F))),
                        ]),
                      ),
                    ]),
                  ),
                );
              });
            }),
            const SizedBox(height: 4),
            const Text('Any difference is noted on your closing report.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.ink),
              onPressed: _busy ? null : () => _close(s, modes),
              child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('Close my shift'),
            ),
          ]);
        },
      ),
    );
  }
}
