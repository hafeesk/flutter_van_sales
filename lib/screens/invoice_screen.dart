import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'edit_line_sheet.dart';
import 'sale_flow.dart';
import 'scanner_screen.dart';
import 'widgets.dart';

/// POS-style Sales Invoice: picture grid (large / compact) or list,
/// filtered by Item Group, with a cart footer.
class ItemsStep extends StatefulWidget {
  const ItemsStep({super.key});
  @override
  State<ItemsStep> createState() => _ItemsStepState();
}

class _ItemsStepState extends State<ItemsStep> {
  String q = '';
  String group = 'All';
  final _search = TextEditingController();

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
      if (q.isEmpty) return group == 'All' || i['item_group'] == group;
      return '${i['item_name']} ${i['item_code']}'.toLowerCase().contains(q.toLowerCase());
    }).toList();

    return Scaffold(
      appBar: flowBar(context, cust == null ? 'Choose customer' : (cust['customer_name'] ?? cust['name']).toString(),
          trailing: cust == null ? null : StatusChip(s.customerStatus(cust['name']).label, s.customerStatus(cust['name']).kind)),
      body: Column(children: [
        const StepHeader(2),
        // ---------- search + scan + layout ----------
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Find any item or code',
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
          ]),
        ),
        // ---------- groups list, then that group's items list ----------
          Expanded(
            child: q.isEmpty && group == 'All'
                ? _GroupPicker(
                    groups: groupNames,
                    count: (g) => sellable.where((i) => i['item_group'] == g).length,
                    inCart: (g) => s.cart.entries.where((e) => s.item(e.key)?['item_group'] == g).fold<double>(0, (a, e) => a + e.value).round(),
                    onTap: (g) => setState(() => group = g),
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                      child: Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => setState(() {
                            group = 'All';
                            q = '';
                            _search.clear();
                          }),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                            child: Row(children: [
                              if (q.isEmpty) groupPicture(s, group, 48, 12) else const SizedBox(width: 48, height: 48, child: Icon(Icons.search)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(q.isEmpty ? group : 'Search results', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                                  Text('${shown.length} items', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                                ]),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
                                child: const Text('Change group', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: shown.isEmpty
                          ? const Center(child: Text('No items on the van for this filter', style: TextStyle(color: AppColors.muted)))
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                              itemCount: shown.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (_, i) => _BigRow(item: shown[i], onAdd: () => _add(s, shown[i]['item_code'])),
                            ),
                    ),
                  ]),
          ),
      ]),
      // ---------- running total + next step ----------
      bottomNavigationBar: BottomActions(children: [
        Row(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('${s.cartUnits.toStringAsFixed(0)} items', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            Text(s.money(s.cartGrand), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: s.cart.isEmpty || cust == null ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReviewStep())),
              child: const Text('Review order →'),
            ),
          ),
        ]),
      ]),
    );
  }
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

/// Group picture: the image attached to the Item Group, else coloured initials.
Widget groupPicture(AppState s, String g, double size, double radius, {double? height}) {
  final h = height ?? size;
  const tints = [
    (Color(0xFFDBEAFE), Color(0xFF1D4ED8)),
    (Color(0xFFFEF3C7), Color(0xFF92400E)),
    (Color(0xFFD1FAE5), Color(0xFF047857)),
    (Color(0xFFFCE7F3), Color(0xFF9D174D)),
    (Color(0xFFEDE9FE), Color(0xFF5B21B6)),
  ];
  Widget initials() {
    final (bg, fg) = tints[g.hashCode.abs() % tints.length];
    final words = g.replaceAll('&', ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
    return Container(
      width: size,
      height: h,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(radius)),
      alignment: Alignment.center,
      child: Text(words.map((w) => w[0].toUpperCase()).join(), style: TextStyle(fontSize: (size < h ? size : h) * 0.34, fontWeight: FontWeight.w800, color: fg)),
    );
  }

  final img = s.groupImage(g);
  if (img.isEmpty) return initials();
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: CachedNetworkImage(
      imageUrl: img,
      httpHeaders: s.imageHeaders,
      width: size,
      height: h,
      fit: BoxFit.cover,
      placeholder: (_, __) => Container(width: size, height: h, color: const Color(0xFFF3F4F6)),
      errorWidget: (_, __, ___) => initials(),
    ),
  );
}

/// Step 1: every item group as a list row with its picture.
class _GroupPicker extends StatelessWidget {
  final List<String> groups;
  final int Function(String) count, inCart;
  final ValueChanged<String> onTap;
  const _GroupPicker({required this.groups, required this.count, required this.inCart, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return ListView(padding: const EdgeInsets.fromLTRB(12, 14, 12, 16), children: [
      const Text('What are you selling?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      const Text('Tap a group', style: TextStyle(fontSize: 14, color: AppColors.muted)),
      const SizedBox(height: 12),
      for (final g in groups)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: inCart(g) > 0 ? AppColors.accent : Colors.white, width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onTap(g),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                child: Row(children: [
                  groupPicture(s, g, 52, 14),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(g, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      Text('${count(g)} items', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                    ]),
                  ),
                  if (inCart(g) > 0)
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(999)),
                      child: Text('${inCart(g)} in order', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  const Icon(Icons.chevron_right, color: AppColors.muted),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Step 2: the group's items, one per row with big − / + buttons.
class _BigRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onAdd;
  const _BigRow({required this.item, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final code = item['item_code'] as String;
    final qty = s.cart[code] ?? 0;
    Widget btn(IconData i, VoidCallback f, {bool primary = false}) => SizedBox(
          width: 52,
          height: 52,
          child: Material(
            color: primary ? AppColors.accent : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: primary ? BorderSide.none : const BorderSide(color: AppColors.line, width: 2),
            ),
            child: InkWell(borderRadius: BorderRadius.circular(16), onTap: f, child: Icon(i, size: 26, color: primary ? Colors.white : AppColors.ink)),
          ),
        );
    return Material(
      color: qty > 0 ? AppColors.accentBg : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onAdd,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ItemPicture(item: item, width: 64, height: 64, radius: BorderRadius.circular(14)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((item['item_name'] ?? code).toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.25)),
                Text(s.money(s.priceOf(code)), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                Text('${fmtQty(s.onVan(code))} on van', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            if (qty > 0) ...[
              btn(Icons.remove, () => s.setQty(code, qty - 1)),
              SizedBox(width: 34, child: Text(fmtQty(qty), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
            ],
            btn(Icons.add, onAdd, primary: true),
          ]),
        ),
      ),
    );
  }
}
