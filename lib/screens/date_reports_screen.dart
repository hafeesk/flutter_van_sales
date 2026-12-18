import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'doc_details.dart';
import 'shift_screens.dart';

/// Which date-range report: daily sales, stock sales (item-wise van movement)
/// or payment collection.
enum RangeReport { sales, stock, collection }

extension on RangeReport {
  String get title => switch (this) {
        RangeReport.sales => 'Daily sales report',
        RangeReport.stock => 'Stock sales report',
        RangeReport.collection => 'Payment collection report',
      };
  String get kind => name;
}

/// One screen for the three reports: a From – To picker with quick ranges,
/// totals at the top, then the detail.
class RangeReportScreen extends StatefulWidget {
  final RangeReport report;
  const RangeReportScreen({super.key, required this.report});
  @override
  State<RangeReportScreen> createState() => _RangeReportScreenState();
}

class _RangeReportScreenState extends State<RangeReportScreen> {
  late DateTime from, to;
  late Future<Map<String, dynamic>> _data;
  String _quick = 'today';
  String _query = '';

  static DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

  @override
  void initState() {
    super.initState();
    from = to = _d(DateTime.now());
    _data = _fetch();
  }

  Future<Map<String, dynamic>> _fetch() => context.read<AppState>().rangeReport(widget.report.kind, from, to);

  void _set(DateTime f, DateTime t, String quick) => setState(() {
        from = f;
        to = t;
        _quick = quick;
        _data = _fetch();
      });

  void _pickQuick(String q) {
    final now = _d(DateTime.now());
    switch (q) {
      case 'today':
        _set(now, now, q);
      case 'yesterday':
        final y = now.subtract(const Duration(days: 1));
        _set(y, y, q);
      case 'week':
        _set(now.subtract(const Duration(days: 6)), now, q);
      case 'month':
        _set(DateTime(now.year, now.month, 1), now, q);
    }
  }

  Future<void> _pickDate(bool isFrom) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? from : to,
      firstDate: DateTime(2020),
      lastDate: _d(DateTime.now()),
    );
    if (picked == null) return;
    var f = isFrom ? picked : from;
    var t = isFrom ? to : picked;
    if (t.isBefore(f)) {
      if (isFrom) {
        t = f;
      } else {
        f = t;
      }
    }
    _set(f, t, '');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final fmt = DateFormat('d MMM yyyy');
    return Scaffold(
      appBar: AppBar(title: Text(widget.report.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => _data = _fetch()),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (k, l) in [('today', 'Today'), ('yesterday', 'Yesterday'), ('week', 'Last 7 days'), ('month', 'This month')])
              ChoiceChip(label: Text(l), selected: _quick == k, onSelected: (_) => _pickQuick(k)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _dateBox('From', fmt.format(from), () => _pickDate(true))),
            const SizedBox(width: 10),
            Expanded(child: _dateBox('To', fmt.format(to), () => _pickDate(false))),
          ]),
          const SizedBox(height: 12),
          FutureBuilder<Map<String, dynamic>>(
            future: _data,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
              }
              if (snap.hasError) {
                return _note(widget.report == RangeReport.stock
                    ? 'No signal. The stock sales report comes from ERPNext\'s stock ledger — try again when online.'
                    : snap.error.toString());
              }
              final r = snap.data!;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (r['online'] != true)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('Offline — worked out from this phone', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ),
                ...switch (widget.report) {
                  RangeReport.sales => _sales(s, r),
                  RangeReport.stock => _stock(s, r),
                  RangeReport.collection => _collection(s, r),
                },
              ]);
            },
          ),
        ]),
      ),
    );
  }

  // ---------------- daily sales ----------------
  List<Widget> _sales(AppState s, Map<String, dynamic> r) {
    final t = Map<String, dynamic>.from(r['totals'] as Map);
    final days = _list(r['days']);
    final rows = _list(r['rows']);
    return [
      _kpis([
        ('Total sales', s.money(t['grand'] as num), '${t['invoices']} invoices'),
        ('Paid now', s.money(t['paid'] as num), 'cash / card / cheque'),
        ('On credit', s.money(t['credit'] as num), 'still to collect'),
        ('VAT', s.money(t['tax'] as num), 'net ${s.money(t['net'] as num)}'),
      ]),
      if (days.length > 1) ...[
        _head('By day'),
        _card([
          for (final d in days)
            _line(_day(d['date']), '${d['invoices']} inv · credit ${s.money(d['credit'] as num)}', s.money(d['grand'] as num)),
        ]),
      ],
      _head('Invoices (${rows.length})'),
      if (rows.isEmpty) _note('No sales in this period.'),
      if (rows.isNotEmpty)
        _card([
          for (final i in rows.reversed)
            _line(
              i['title'].toString(),
              '${_day(i['date'])} ${i['time'] ?? ''} · ${i['ref']}${(i['outstanding'] as num? ?? 0) > 0 ? ' · credit ${s.money(i['outstanding'] as num)}' : ''}',
              s.money(i['amount'] as num),
              onTap: () => openReportRow(context, i),
            ),
        ]),
    ];
  }

  // ---------------- stock sales ----------------
  List<Widget> _stock(AppState s, Map<String, dynamic> r) {
    final t = Map<String, dynamic>.from(r['totals'] as Map);
    final rows = _list(r['rows'])
        .where((i) => _query.isEmpty || '${i['item_name']} ${i['item_code']} ${i['item_group']}'.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    String q(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
    return [
      _kpis([
        ('Qty sold', q(t['sold'] as num), 'value ${s.money(t['sold_amount'] as num)}'),
        ('Loaded', q(t['loaded'] as num), 'into ${r['warehouse']}'),
        ('Opening', q(t['opening'] as num), 'at start of ${_day(r['from'])}'),
        ('Closing', q(t['closing'] as num), 'at end of ${_day(r['to'])}'),
      ]),
      const SizedBox(height: 12),
      TextField(
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search item, code or group', isDense: true),
        onChanged: (v) => setState(() => _query = v.trim()),
      ),
      _head('Items (${rows.length})'),
      if (rows.isEmpty) _note('No stock movement in this period.'),
      for (final i in rows)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(i['item_name'].toString(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
              Text(s.money(i['sold_amount'] as num), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
            Text('${i['item_code']}${i['uom'] != null ? ' · ${i['uom']}' : ''}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 8),
            Row(children: [
              _cell('Opening', q(i['opening'] as num)),
              _cell('Loaded', q(i['loaded'] as num)),
              _cell('Sold', q(i['sold'] as num), color: AppColors.accent),
              _cell('Return', q(i['returned'] as num)),
              _cell('Out', q(i['other_out'] as num)),
              _cell('Closing', q(i['closing'] as num), bold: true),
            ]),
          ]),
        ),
    ];
  }

  // ---------------- payment collection ----------------
  List<Widget> _collection(AppState s, Map<String, dynamic> r) {
    final t = Map<String, dynamic>.from(r['totals'] as Map);
    final modes = _list(r['modes']);
    final days = _list(r['days']);
    final rows = _list(r['rows']);
    return [
      _kpis([
        ('Collected', s.money(t['amount'] as num), '${t['count']} payments'),
        for (final m in modes.take(3)) (m['mode'].toString(), s.money(m['amount'] as num), ''),
      ]),
      if (days.length > 1) ...[
        _head('By day'),
        _card([for (final d in days) _line(_day(d['date']), '${d['count']} payments', s.money(d['amount'] as num))]),
      ],
      if (modes.length > 3) ...[
        _head('By payment mode'),
        _card([for (final m in modes) _line(m['mode'].toString(), '', s.money(m['amount'] as num))]),
      ],
      _head('Payments (${rows.length})'),
      if (rows.isEmpty) _note('No payments in this period.'),
      if (rows.isNotEmpty)
        _card([
          for (final p in rows.reversed)
            _line(
              p['title'].toString(),
              '${_day(p['date'])} ${p['time'] ?? ''} · ${p['mode']}${(p['reference_no'] ?? '').toString().isNotEmpty ? ' #${p['reference_no']}' : ''}',
              s.money(p['amount'] as num),
              onTap: () => openReportRow(context, p),
            ),
        ]),
    ];
  }

  // ---------------- bits ----------------
  static List<Map<String, dynamic>> _list(Object? v) => (v as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  String _day(Object? ymd) {
    final d = DateTime.tryParse('$ymd');
    return d == null ? '$ymd' : DateFormat('EEE d MMM').format(d);
  }

  Widget _dateBox(String label, String value, VoidCallback onTap) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ]),
              ),
              const Icon(Icons.calendar_today, size: 18, color: AppColors.accent),
            ]),
          ),
        ),
      );

  Widget _kpis(List<(String, String, String)> k) => GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.9,
        children: [
          for (final (label, value, sub) in k)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                FittedBox(child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
        ],
      );

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      );

  Widget _card(List<Widget> children) => Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          for (var n = 0; n < children.length; n++) ...[
            if (n > 0) const Divider(height: 1, indent: 14, endIndent: 14),
            children[n],
          ],
        ]),
      );

  Widget _line(String title, String sub, String value, {VoidCallback? onTap}) => ListTile(
        onTap: onTap,
        dense: true,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        subtitle: sub.isEmpty ? null : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      );

  Widget _cell(String label, String value, {Color? color, bool bold = false}) => Expanded(
        child: Column(children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
          Text(value, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color ?? AppColors.ink)),
        ]),
      );

  Widget _note(String t) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(16)),
        child: Text(t, style: const TextStyle(color: Color(0xFF78350F), fontWeight: FontWeight.w600)),
      );
}

/// ⋮ › Opening entry: the open shift's POS Opening Entry — number, start
/// time, opening amounts, sync state — with a shortcut to End my day.
class OpeningEntryScreen extends StatelessWidget {
  const OpeningEntryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final sh = s.shift;
    final start = DateTime.tryParse('${sh?['start'] ?? ''}');
    final opening = (sh?['opening'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final total = opening.fold<double>(0, (a, b) => a + ((b['amount'] ?? 0) as num).toDouble());
    Widget row(String l, String v, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(l, style: const TextStyle(color: AppColors.muted))),
            Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Opening entry', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
      body: sh == null
          ? const Center(child: Text('No shift is open.'))
          : ListView(padding: const EdgeInsets.all(16), children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.play_circle_outline, color: AppColors.good),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('Shift open', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: s.shiftIsLocal ? AppColors.warnBg : AppColors.goodBg, borderRadius: BorderRadius.circular(20)),
                      child: Text(s.shiftIsLocal ? 'Waiting for signal' : 'In ERPNext',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: s.shiftIsLocal ? AppColors.warn : AppColors.good)),
                    ),
                  ]),
                  const Divider(height: 24),
                  row('POS Opening Entry', s.shiftIsLocal ? 'Not synced yet' : '${sh['name']}'),
                  row('Opened', start == null ? '-' : DateFormat('EEE d MMM, h:mm a').format(start.toLocal())),
                  row('Van (POS Profile)', s.posProfile),
                  row('Warehouse', s.warehouse),
                  row('Salesman', s.user),
                ]),
              ),
              const SizedBox(height: 12),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
                child: Text('Opening amounts', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                child: Column(children: [
                  for (final b in opening) row('${b['mode']}', s.money((b['amount'] ?? 0) as num)),
                  const Divider(),
                  row('Total ${s.currency}', s.money(total), bold: true),
                ]),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.ink),
                onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CloseShiftScreen())),
                icon: const Icon(Icons.nightlight_outlined),
                label: const Text('End my day (closing entry)'),
              ),
            ]),
    );
  }
}
