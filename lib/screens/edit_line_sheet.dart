import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'invoice_screen.dart';

/// Quantity without ".00" when whole.
String fmtQty(num q) => q % 1 == 0 ? q.toStringAsFixed(0) : q.toStringAsFixed(2);

/// Type the quantity (and the price, when the POS Profile allows it) for one item.
Future<void> editLineSheet(BuildContext context, String code) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditLine(code: code),
    );

class _EditLine extends StatefulWidget {
  final String code;
  const _EditLine({required this.code});
  @override
  State<_EditLine> createState() => _EditLineState();
}

class _EditLineState extends State<_EditLine> {
  late final AppState s = context.read<AppState>();
  late final _qty = TextEditingController(text: fmtQty(s.cart[widget.code] ?? 1));
  late final _rate = TextEditingController(text: s.money(s.rateOf(widget.code)));
  String? _error;

  double _n(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;

  void _step(double by) {
    final q = _n(_qty) + by;
    if (q < 0) return;
    setState(() => _qty.text = fmtQty(q));
  }

  void _save() {
    final qty = _n(_qty), rate = _n(_rate), onVan = s.onVan(widget.code);
    if (qty <= 0) return setState(() => _error = 'Enter a quantity');
    if (qty > onVan) return setState(() => _error = 'Only ${fmtQty(onVan)} on the van');
    if (s.canChangeRate && rate <= 0) return setState(() => _error = 'Enter a price');
    s.setQty(widget.code, qty);
    if (s.canChangeRate) s.setRate(widget.code, rate);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.code;
    final item = s.item(code) ?? {'item_code': code, 'item_name': code};
    final list = s.priceOf(code);
    final qty = _n(_qty), rate = s.canChangeRate ? _n(_rate) : s.rateOf(code);
    final changed = s.canChangeRate && (rate - list).abs() >= 0.0005;
    final inCart = s.cart.containsKey(code);
    final big = const TextStyle(fontSize: 26, fontWeight: FontWeight.w800);
    final numKeys = const TextInputType.numberWithOptions(decimal: true);
    final numOnly = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            ItemPicture(item: item, width: 56, height: 56, radius: BorderRadius.circular(12)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((item['item_name'] ?? code).toString(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                Text('${fmtQty(s.onVan(code))} on the van · ${item['uom'] ?? ''}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          // ---------- quantity ----------
          const Text('Quantity', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(children: [
            SizedBox(
              width: 60,
              height: 60,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(60, 60), padding: EdgeInsets.zero),
                onPressed: () => _step(-1),
                child: const Icon(Icons.remove),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _qty,
                autofocus: true,
                keyboardType: numKeys,
                inputFormatters: numOnly,
                textAlign: TextAlign.center,
                style: big,
                onTap: () => _qty.selection = TextSelection(baseOffset: 0, extentOffset: _qty.text.length),
                onChanged: (_) => setState(() => _error = null),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 60,
              height: 60,
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(60, 60), padding: EdgeInsets.zero),
                onPressed: () => _step(1),
                child: const Icon(Icons.add),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          // ---------- price ----------
          Row(children: [
            const Expanded(child: Text('Price each', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
            if (changed)
              TextButton(
                onPressed: () => setState(() => _rate.text = s.money(list)),
                child: Text('Use list price ${s.money(list)}'),
              ),
          ]),
          const SizedBox(height: 6),
          TextField(
            controller: _rate,
            enabled: s.canChangeRate,
            keyboardType: numKeys,
            inputFormatters: numOnly,
            style: big,
            decoration: InputDecoration(
              suffixText: s.currency,
              helperText: s.canChangeRate
                  ? (changed ? 'List price ${s.money(list)} · changed for this sale' : 'List price · type a new price to change it')
                  : 'Price changes are off (POS Profile › Allow User to Edit Rate)',
            ),
            onTap: () => _rate.selection = TextSelection(baseOffset: 0, extentOffset: _rate.text.length),
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Text('${fmtQty(qty)} × ${s.money(rate)}', style: const TextStyle(fontSize: 15, color: AppColors.muted)),
              const Spacer(),
              Text('${s.money(qty * rate)} ${s.currency}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ]),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: const TextStyle(color: AppColors.bad, fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 14),
          Row(children: [
            if (inCart) ...[
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.bad),
                  onPressed: () {
                    s.setQty(code, 0);
                    Navigator.pop(context);
                  },
                  child: const Text('Remove'),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(flex: 2, child: FilledButton(onPressed: _save, child: Text(inCart ? 'Save' : 'Add to order'))),
          ]),
        ]),
      ),
    );
  }
}

/// Qty box (− / +) × Price box = line total, typed straight into the row.
/// Price is locked unless POS Profile › Allow User to Edit Rate is ticked.
class InlineLineEditor extends StatefulWidget {
  final String code;
  /// Quantity only: the price is shown, not editable.
  final bool qtyOnly;
  const InlineLineEditor({super.key, required this.code, this.qtyOnly = false});
  @override
  State<InlineLineEditor> createState() => _InlineLineEditorState();
}

class _InlineLineEditorState extends State<InlineLineEditor> {
  final _qty = TextEditingController(), _rate = TextEditingController();
  final _qtyFocus = FocusNode(), _rateFocus = FocusNode();
  String? _warn;

  double? _n(String t) => double.tryParse(t.trim().replaceAll(',', '.'));

  @override
  void initState() {
    super.initState();
    // when a box loses focus, show the value actually used
    _qtyFocus.addListener(() => !_qtyFocus.hasFocus ? setState(() {}) : null);
    _rateFocus.addListener(() => !_rateFocus.hasFocus ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _qty.dispose();
    _rate.dispose();
    _qtyFocus.dispose();
    _rateFocus.dispose();
    super.dispose();
  }

  void _typedQty(AppState s, String t) {
    final q = _n(t);
    if (q == null || q <= 0) return setState(() => _warn = 'Enter a quantity (bin removes the item)');
    final max = s.onVan(widget.code);
    if (q > max) {
      s.setQty(widget.code, max);
      return setState(() => _warn = 'Only ${fmtQty(max)} on the van');
    }
    setState(() => _warn = null);
    s.setQty(widget.code, q);
  }

  void _typedRate(AppState s, String t) {
    final r = _n(t);
    if (r == null || r <= 0) return setState(() => _warn = 'Enter a price');
    setState(() => _warn = null);
    s.setRate(widget.code, r);
  }

  void _select(TextEditingController c) => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final code = widget.code;
    final qty = s.cart[code] ?? 0, rate = s.rateOf(code);
    // keep the boxes in step with − / + and reset, but never while typing
    final syncQty = !_qtyFocus.hasFocus && _n(_qty.text) != qty, syncRate = !_rateFocus.hasFocus && _n(_rate.text) != rate;
    if (_qty.text.isEmpty && _rate.text.isEmpty) {
      _qty.text = fmtQty(qty); // first build: nothing listens yet
      _rate.text = s.money(rate);
    } else if (syncQty || syncRate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (syncQty) _qty.text = fmtQty(qty);
        if (syncRate) _rate.text = s.money(rate);
      });
    }
    final canPrice = s.canChangeRate && !widget.qtyOnly;
    final changed = s.rateChanged(code);
    const label = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted);
    const keys = TextInputType.numberWithOptions(decimal: true);
    final only = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    InputDecoration box(bool focus) => InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.line, width: 2)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.accent, width: 3)),
          disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0), width: 2)),
          filled: !focus,
          fillColor: const Color(0xFFF8FAFC),
        );
    Widget sq(IconData i, VoidCallback f, {bool primary = false}) => SizedBox(
          width: 40,
          height: 48,
          child: Material(
            color: primary ? AppColors.accent : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(borderRadius: BorderRadius.circular(10), onTap: f, child: Icon(i, size: 20, color: primary ? Colors.white : AppColors.ink)),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          flex: 5,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Qty', style: label),
            const SizedBox(height: 4),
            Row(children: [
              sq(Icons.remove, () {
                _qtyFocus.unfocus();
                s.setQty(code, qty - 1);
              }),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  controller: _qty,
                  focusNode: _qtyFocus,
                  keyboardType: keys,
                  inputFormatters: only,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  decoration: box(_qtyFocus.hasFocus),
                  onTap: () => _select(_qty),
                  onChanged: (t) => _typedQty(s, t),
                ),
              ),
              const SizedBox(width: 4),
              sq(Icons.add, () {
                _qtyFocus.unfocus();
                if (qty + 1 > s.onVan(code)) return setState(() => _warn = 'Only ${fmtQty(s.onVan(code))} on the van');
                s.setQty(code, qty + 1);
              }, primary: true),
            ]),
          ]),
        ),
        const Padding(padding: EdgeInsets.fromLTRB(6, 0, 6, 14), child: Text('×', style: TextStyle(fontSize: 16, color: AppColors.muted))),
        Expanded(
          flex: 3,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Price', style: label),
            const SizedBox(height: 4),
            TextField(
              controller: _rate,
              focusNode: _rateFocus,
              enabled: canPrice,
              keyboardType: keys,
              inputFormatters: only,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: changed ? const Color(0xFF1D4ED8) : AppColors.ink),
              decoration: box(_rateFocus.hasFocus),
              onTap: () => _select(_rate),
              onChanged: (t) => _typedRate(s, t),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Text('Total', style: label),
          const SizedBox(height: 4),
          SizedBox(
            height: 48,
            child: Center(child: Text(s.money(qty * rate), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          ),
        ]),
      ]),
      if (changed || _warn != null || (!canPrice && !widget.qtyOnly))
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            if (_warn != null)
              Expanded(child: Text(_warn!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.bad)))
            else if (changed)
              Expanded(
                child: Row(children: [
                  const Text('List price ', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  Text(s.money(s.priceOf(code)), style: const TextStyle(fontSize: 12, color: AppColors.muted, decoration: TextDecoration.lineThrough)),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(44, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                    onPressed: () {
                      _rateFocus.unfocus();
                      s.setRate(code, null);
                    },
                    child: const Text('reset', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ]),
              )
            else
              const Expanded(child: Text('Price locked · POS Profile › Allow User to Edit Rate', style: TextStyle(fontSize: 11, color: AppColors.muted))),
          ]),
        ),
    ]);
  }
}
