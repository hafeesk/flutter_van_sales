import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import '../services/printer.dart';
import 'scanner_screen.dart';
import 'widgets.dart';

/// POS-style Sales Invoice: picture grid (large / compact) or list,
/// filtered by Item Group, with a cart footer.
class InvoiceScreen extends StatefulWidget {
  const InvoiceScreen({super.key});
  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  String q = '';
  String group = 'All';
  bool _busy = false;

  Future<void> _scan(AppState s) async {
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScannerScreen()));
    if (code == null || !mounted) return;
    final item = s.itemByBarcode(code);
    if (item == null) {
      toast(context, 'No item with barcode $code', error: true);
    } else if (s.onVan(item) <= (s.cart[item] ?? 0)) {
      toast(context, 'No more ${s.item(item)?['item_name']} on the van', error: true);
    } else {
      s.addItem(item);
    }
  }

  Future<void> _save(AppState s, {required bool collect}) async {
    setState(() => _busy = true);
    try {
      final id = await s.saveInvoice(onCredit: !collect);
      if (!mounted) return;
      toast(context, 'Invoice saved — it syncs to ERPNext automatically');
      if (PrinterService.autoPrint && PrinterService.isSetUp) {
        final doc = s.localDoc(id);
        if (doc != null) {
          // don't block the sale if the printer is off; the driver can reprint from ⋮
          PrinterService.printInvoice(s, doc).catchError((e) {
            if (mounted) toast(context, 'Saved, but not printed: $e', error: true);
          });
        }
      }
      if (collect) s.setTab(3);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _add(AppState s, String code) {
    if ((s.cart[code] ?? 0) >= s.onVan(code)) {
      toast(context, 'Only ${s.onVan(code).toStringAsFixed(0)} on the van', error: true);
      return;
    }
    s.addItem(code);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cust = s.customer(s.cartCustomer);
    final sellable = s.items.where((i) => s.onVan(i['item_code']) > 0 || s.cart.containsKey(i['item_code'])).toList();
    final groupNames = s.itemGroups.map((g) => g['name'] as String).where((g) => sellable.any((i) => i['item_group'] == g)).toList();
    final shown = sellable.where((i) {
      if (group != 'All' && i['item_group'] != group) return false;
      if (q.isEmpty) return true;
      return '${i['item_name']} ${i['item_code']}'.toLowerCase().contains(q.toLowerCase());
    }).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: InkWell(
          onTap: () async {
            final c = await pickCustomer(context);
            if (c != null) s.selectCustomer(c);
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('POS Invoice', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text(cust == null ? 'Tap to choose customer' : '${cust['customer_name']} · ${s.profile['price_list'] ?? ''}',
                style: TextStyle(fontSize: 12, color: cust == null ? AppColors.accent : AppColors.muted)),
          ]),
        ),
        actions: [
          if (cust != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Pill(
                s.creditLimit(cust['name']) > 0 ? 'Credit ${s.money(s.creditLimit(cust['name']) - s.outstanding(cust['name']))}' : 'No limit',
                fg: AppColors.good,
                bg: AppColors.goodBg,
              ),
            ),
        ],
      ),
      body: Column(children: [
        // ---------- search + scan + layout ----------
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(children: [
            Expanded(
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search item or code',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                onChanged: (v) => setState(() => q = v),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(tooltip: 'Scan barcode', onPressed: () => _scan(s), icon: const Icon(Icons.qr_code_scanner)),
            const SizedBox(width: 4),
            SegmentedButton<String>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.padded),
              segments: const [
                ButtonSegment(value: 'grid2', icon: Icon(Icons.grid_view_rounded, size: 18), tooltip: 'Large grid'),
                ButtonSegment(value: 'grid3', icon: Icon(Icons.apps_rounded, size: 18), tooltip: 'Compact grid'),
                ButtonSegment(value: 'list', icon: Icon(Icons.view_list_rounded, size: 18), tooltip: 'List'),
              ],
              selected: {s.posLayout},
              onSelectionChanged: (v) => s.posLayout = v.first,
            ),
          ]),
        ),
        // ---------- item group chips ----------
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            children: ['All', ...groupNames].map((g) {
              final on = g == group;
              final count = g == 'All' ? sellable.length : sellable.where((i) => i['item_group'] == g).length;
              final img = g == 'All' ? '' : s.groupImage(g);
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: on,
                  onSelected: (_) => setState(() => group = g),
                  avatar: img.isEmpty
                      ? const Icon(Icons.apps, size: 18)
                      : CircleAvatar(backgroundImage: CachedNetworkImageProvider(img, headers: s.imageHeaders)),
                  label: Text('$g  $count'),
                  showCheckmark: false,
                ),
              );
            }).toList(),
          ),
        ),
        // ---------- items ----------
        Expanded(
          child: shown.isEmpty
              ? const Center(child: Text('No items on the van for this filter', style: TextStyle(color: AppColors.muted)))
              : switch (s.posLayout) {
                  'list' => ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: shown.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, i) => _ListRow(item: shown[i], onAdd: () => _add(s, shown[i]['item_code'])),
                    ),
                  'grid3' => GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      // ~3 columns on a phone, more on a tablet
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 140, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.66),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => _Card(item: shown[i], compact: true, onAdd: () => _add(s, shown[i]['item_code'])),
                    ),
                  _ => GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      // 2 columns on a phone, 4-6 on a tablet
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 210, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.72),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => _Card(item: shown[i], compact: false, onAdd: () => _add(s, shown[i]['item_code'])),
                    ),
                },
        ),
      ]),
      // ---------- totals + actions ----------
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.line))),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
              child: Text('${s.cart.length} lines · ${s.cartUnits.toStringAsFixed(0)} units · Net ${s.money(s.cartNet)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ),
            if (s.taxRate > 0) Text('Tax ${s.money(s.cartTax)}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
          Row(children: [
            const Expanded(child: Text('Grand total', style: TextStyle(fontWeight: FontWeight.w600))),
            Text('${s.money(s.cartGrand)} ${s.currency}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: s.cart.isEmpty ? null : () => _showCart(context),
                icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                label: Text('Cart ${s.cart.length}'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: _busy || s.cart.isEmpty ? null : () => _save(s, collect: false), child: const Text('On credit'))),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(onPressed: _busy || s.cart.isEmpty ? null : () => _save(s, collect: true), child: const Text('Pay'))),
          ]),
        ]),
      ),
    );
  }

  void _showCart(BuildContext context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => Consumer<AppState>(
          builder: (context, s, __) => SizedBox(
            height: MediaQuery.of(context).size.height * 0.6,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  const Expanded(child: Text('Cart', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                  TextButton(onPressed: () => [...s.cart.keys].forEach((k) => s.setQty(k, 0)), child: const Text('Clear all')),
                ]),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: s.cart.keys.map((code) => _ListRow(item: s.item(code) ?? {'item_code': code, 'item_name': code}, onAdd: () => _add(s, code))).toList(),
                ),
              ),
            ]),
          ),
        ),
      );
}

/// Picture with item → item group fallback, cached for offline use.
class ItemPicture extends StatelessWidget {
  final Map<String, dynamic> item;
  final double? width, height;
  final BorderRadius radius;
  const ItemPicture({super.key, required this.item, this.width, this.height, this.radius = BorderRadius.zero});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final pic = s.itemPicture(item);
    final fallback = Container(
      width: width,
      height: height,
      color: const Color(0xFFF3F4F6),
      alignment: Alignment.center,
      child: Text(
        (item['item_name'] ?? '?').toString().characters.first.toUpperCase(),
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.muted),
      ),
    );
    return ClipRRect(
      borderRadius: radius,
      child: pic.url.isEmpty
          ? fallback
          : CachedNetworkImage(
              imageUrl: pic.url,
              httpHeaders: s.imageHeaders,
              width: width,
              height: height,
              fit: BoxFit.cover,
              placeholder: (_, __) => Container(width: width, height: height, color: const Color(0xFFF3F4F6)),
              errorWidget: (_, __, ___) => fallback,
            ),
    );
  }
}

class _Stepper extends StatelessWidget {
  final String code;
  final VoidCallback onAdd;
  const _Stepper({required this.code, required this.onAdd});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final qty = s.cart[code] ?? 0;
    return Container(
      decoration: BoxDecoration(color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: 'Decrease', visualDensity: VisualDensity.compact, onPressed: () => s.setQty(code, qty - 1), icon: const Icon(Icons.remove, size: 18)),
        Text(qty.toStringAsFixed(0), style: const TextStyle(fontWeight: FontWeight.w700)),
        IconButton(tooltip: 'Increase', visualDensity: VisualDensity.compact, onPressed: onAdd, icon: const Icon(Icons.add, size: 18)),
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool compact;
  final VoidCallback onAdd;
  const _Card({required this.item, required this.compact, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final code = item['item_code'] as String;
    final qty = s.cart[code] ?? 0;
    final left = s.onVan(code) - qty;
    final low = left <= s.lowStockAt;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(compact ? 12 : 14),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(compact ? 12 : 14),
        side: BorderSide(color: qty > 0 ? AppColors.accent : Colors.white, width: 2),
      ),
      child: InkWell(
        onTap: onAdd,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              ItemPicture(item: item),
              if (qty > 0)
                Positioned(
                  top: 6,
                  right: 6,
                  child: CircleAvatar(
                    radius: compact ? 11 : 13,
                    backgroundColor: AppColors.accent,
                    child: Text(qty.toStringAsFixed(0), style: TextStyle(fontSize: compact ? 11 : 12, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(compact ? 8 : 10, 6, compact ? 8 : 10, compact ? 6 : 2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item['item_name'] ?? code, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 11 : 13, fontWeight: FontWeight.w600, height: 1.2)),
              const SizedBox(height: 2),
              if (compact)
                Row(children: [
                  Expanded(child: Text(s.money(s.priceOf(code)), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                  Text(left.toStringAsFixed(0), style: TextStyle(fontSize: 10, color: low ? AppColors.warn : AppColors.muted)),
                ])
              else
                Text('Van: ${left.toStringAsFixed(0)} · $code', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: low ? AppColors.warn : AppColors.muted)),
            ]),
          ),
          if (!compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 6, 8),
              child: Row(children: [
                Expanded(child: Text(s.money(s.priceOf(code)), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                qty > 0
                    ? _Stepper(code: code, onAdd: onAdd)
                    : FilledButton.tonal(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                        onPressed: onAdd,
                        child: const Text('+ Add'),
                      ),
              ]),
            ),
          if (compact && qty > 0)
            InkWell(
              onTap: () => s.setQty(code, qty - 1),
              child: Container(
                height: 28,
                alignment: Alignment.center,
                color: const Color(0xFFF9FAFB),
                child: const Text('− 1', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
              ),
            ),
        ]),
      ),
    );
  }
}

class _ListRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onAdd;
  const _ListRow({required this.item, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final code = item['item_code'] as String;
    final qty = s.cart[code] ?? 0;
    final left = s.onVan(code) - qty;
    return Material(
      color: qty > 0 ? const Color(0xFFEFF6FF) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onAdd,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            ItemPicture(item: item, width: 52, height: 52, radius: BorderRadius.circular(10)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item['item_name'] ?? code, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text('$code · Van: ${left.toStringAsFixed(0)}', style: TextStyle(fontSize: 11, color: left <= s.lowStockAt ? AppColors.warn : AppColors.muted)),
                Text(s.money(s.priceOf(code)), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              ]),
            ),
            qty > 0
                ? _Stepper(code: code, onAdd: onAdd)
                : IconButton.filledTonal(tooltip: 'Add', onPressed: onAdd, icon: const Icon(Icons.add)),
          ]),
        ),
      ),
    );
  }
}
