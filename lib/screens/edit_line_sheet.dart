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
