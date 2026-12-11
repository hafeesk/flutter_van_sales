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

  static const mostSold = '__most_sold__';

  /// Group picker next to the search box: same list as the side bar.
  Future<void> _pickGroup(AppState s, List<String> groups, int Function(String) count) async {
    final g = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
            for (final g in [mostSold, 'All', ...groups])
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                selected: g == group,
                selectedTileColor: AppColors.accentBg,
                leading: _railPicture(s, g, 44),
                title: Text(_label(g), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: g == mostSold ? const Text('Whole company, last 30 days') : Text('${count(g)} items'),
                onTap: () => Navigator.pop(ctx, g),
              ),
          ]),
        ),
      ),
    );
    if (g != null) {
      setState(() {
        group = g;
        q = '';
        _search.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cust = s.customer(s.cartCustomer);
    final sellable = s.items.where((i) => s.onVan(i['item_code']) > 0 || s.cart.containsKey(i['item_code'])).toList();
    final perGroup = <String, int>{};
    for (final i in sellable) {
      final g = (i['item_group'] ?? '').toString();
      perGroup[g] = (perGroup[g] ?? 0) + 1;
    }
    final groupNames = s.itemGroups.map((g) => g['name'] as String).where(perGroup.containsKey).toList();
    int count(String g) => g == 'All' ? sellable.length : perGroup[g] ?? 0;
    final cartPerGroup = <String, double>{};
    for (final e in s.cart.entries) {
      final g = (s.item(e.key)?['item_group'] ?? '').toString();
      cartPerGroup[g] = (cartPerGroup[g] ?? 0) + e.value;
    }
    final sold = s.mostSold(days: 30);
    List<Map<String, dynamic>> shown;
    if (q.isNotEmpty) {
      shown = sellable.where((i) => '${i['item_name']} ${i['item_code']}'.toLowerCase().contains(q.toLowerCase())).toList();
    } else if (group == mostSold) {
      final byCode = {for (final i in sellable) i['item_code']: i};
      shown = [for (final e in sold.entries) if (byCode[e.key] != null) byCode[e.key]!];
    } else {
      shown = sellable.where((i) => group == 'All' || i['item_group'] == group).toList();
    }
    final title = q.isNotEmpty ? 'Search results' : _label(group);

    return Scaffold(
      resizeToAvoidBottomInset: false, // no relayout of the whole list while the keyboard opens
      appBar: flowBar(context, cust == null ? 'Choose customer' : (cust['customer_name'] ?? cust['name']).toString(),
          trailing: cust == null ? null : StatusChip(s.customerStatus(cust['name']).label, s.customerStatus(cust['name']).kind)),
      body: Column(children: [
        const StepHeader(2),
        // ---------- search + group picker + scan ----------
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Item name or code',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                onChanged: (v) => setState(() => q = v),
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.accent, width: 2)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _pickGroup(s, groupNames, count),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      _railPicture(s, group, 30),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(_label(group),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8))),
                      ),
                      const Icon(Icons.expand_more, size: 18, color: Color(0xFF1D4ED8)),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(tooltip: 'Scan barcode', onPressed: () => _scan(s), icon: const Icon(Icons.qr_code_scanner)),
          ]),
        ),
        // ---------- group side bar + item list ----------
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _GroupRail(
                groups: [mostSold, 'All', ...groupNames],
                selected: q.isNotEmpty ? '' : group,
                label: _label,
                picture: (g, size) => _railPicture(s, g, size),
                inCart: (g) => g == mostSold || g == 'All' ? 0 : (cartPerGroup[g] ?? 0).round(),
                onTap: (g) => setState(() {
                  group = g;
                  q = '';
                  _search.clear();
                }),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      TextSpan(
                          text: group == mostSold && q.isEmpty ? '  · whole company, 30 days' : '  · ${shown.length} items',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted)),
                    ])),
                  ),
                  Expanded(
                    child: shown.isEmpty
                        ? Center(
                            child: Text(group == mostSold && q.isEmpty ? 'No sales in the last 30 days yet' : 'No items on the van for this filter',
                                style: const TextStyle(color: AppColors.muted)))
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(10, 0, 12, 16),
                            itemCount: shown.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) => _ListRow(
                              item: shown[i],
                              rank: group == mostSold && q.isEmpty ? i + 1 : null,
                              sold: group == mostSold && q.isEmpty ? sold[shown[i]['item_code']] : null,
                              onAdd: () => _add(s, shown[i]['item_code']),
                            ),
                          ),
                  ),
                ]),
              ),
            ]),
          ),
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

  static String _label(String g) => g == mostSold ? 'Most sold' : (g == 'All' ? 'All items' : g);

  Widget _railPicture(AppState s, String g, double size) {
    if (g == mostSold) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFFEA580C)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(size * 0.3),
        ),
        child: Icon(Icons.local_fire_department, color: Colors.white, size: size * 0.55),
      );
    }
    if (g == 'All') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(size * 0.3)),
        child: Icon(Icons.apps_rounded, color: Colors.white, size: size * 0.5),
      );
    }
    return groupPicture(s, g, size, size * 0.3);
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

/// Item groups down the left side ("Most sold" and "All" first), each with
/// the picture attached to the Item Group in ERPNext.
class _GroupRail extends StatelessWidget {
  final List<String> groups;
  final String selected;
  final String Function(String) label;
  final Widget Function(String, double) picture;
  final int Function(String) inCart;
  final ValueChanged<String> onTap;
  const _GroupRail({required this.groups, required this.selected, required this.label, required this.picture, required this.inCart, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final railW = wide ? 112.0 : 86.0, pic = wide ? 64.0 : 52.0;
    return Container(
      width: railW,
      decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.only(topRight: Radius.circular(18), bottomRight: Radius.circular(18))),
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        itemCount: groups.length,
        itemBuilder: (_, i) {
          final g = groups[i];
          final on = g == selected;
          final hot = g == _ItemsStepState.mostSold;
          final n = inCart(g);
          return Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Material(
              color: on ? (hot ? const Color(0xFFFEF3C7) : AppColors.accentBg) : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onTap(g),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: Column(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      picture(g, pic),
                      if (n > 0)
                        Positioned(
                          top: -5,
                          right: -5,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 22),
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(11), border: Border.all(color: Colors.white, width: 2)),
                            alignment: Alignment.center,
                            child: Text('$n', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      label(g),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: wide ? 13 : 11.5,
                        height: 1.15,
                        fontWeight: on || hot ? FontWeight.w800 : FontWeight.w600,
                        color: hot ? const Color(0xFFB45309) : (on ? const Color(0xFF1D4ED8) : AppColors.muted),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One item per row: picture, name, price, stock; Add, then − n +.
class _ListRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onAdd;
  final int? rank;
  final double? sold;
  const _ListRow({required this.item, required this.onAdd, this.rank, this.sold});

  /// Tap the number to type the quantity.
  Future<void> _typeQty(BuildContext context, AppState s, String code) async {
    final max = s.onVan(code);
    final c = TextEditingController(text: fmtQty(s.cart[code] ?? 0));
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    String? err;
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          void ok() {
            final n = double.tryParse(c.text.trim().replaceAll(',', '.'));
            if (n == null || n < 0) return set(() => err = 'Enter a number');
            if (n > max) return set(() => err = 'Only ${fmtQty(max)} on the van');
            Navigator.pop(ctx, n);
          }

          return AlertDialog(
            title: Text((item['item_name'] ?? code).toString(), style: const TextStyle(fontSize: 18)),
            content: TextField(
              controller: c,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              decoration: InputDecoration(labelText: 'Quantity', helperText: '${fmtQty(max)} on the van', errorText: err),
              onSubmitted: (_) => ok(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), onPressed: ok, child: const Text('OK')),
            ],
          );
        },
      ),
    );
    if (v != null) s.setQty(code, v);
  }

  @override
  Widget build(BuildContext context) {
    final code = item['item_code'] as String;
    // only this row rebuilds when its quantity changes
    final qty = context.select<AppState, double>((s) => s.cart[code] ?? 0);
    final s = context.read<AppState>();
    final left = s.onVan(code) - qty;
    return Material(
      color: qty > 0 ? AppColors.accentBg : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onAdd,
        onLongPress: () => _typeQty(context, s, code),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Stack(clipBehavior: Clip.none, children: [
              ItemPicture(item: item, width: 52, height: 52, radius: BorderRadius.circular(12)),
              if (rank != null)
                Positioned(
                  top: -5,
                  left: -5,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(color: const Color(0xFFEA580C), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                    alignment: Alignment.center,
                    child: Text('$rank', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
            ]),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((item['item_name'] ?? code).toString(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1E293B))),
                Text.rich(TextSpan(children: [
                  TextSpan(text: s.money(s.priceOf(code)), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                  TextSpan(
                    text: sold != null ? '  · ${fmtQty(sold!)} sold' : '  · ${fmtQty(s.onVan(code))} left',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: sold != null ? const Color(0xFFB45309) : (left <= s.lowStockAt ? AppColors.warn : AppColors.muted),
                    ),
                  ),
                ])),
              ]),
            ),
            const SizedBox(width: 6),
            if (qty > 0)
              Container(
                decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(tooltip: 'One less', visualDensity: VisualDensity.compact, onPressed: () => s.setQty(code, qty - 1), icon: const Icon(Icons.remove, size: 20)),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _typeQty(context, s, code),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.line)),
                      child: Text(fmtQty(qty), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  IconButton(tooltip: 'One more', visualDensity: VisualDensity.compact, onPressed: onAdd, icon: const Icon(Icons.add, size: 20)),
                ]),
              )
            else
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(64, 44), padding: const EdgeInsets.symmetric(horizontal: 12), side: const BorderSide(color: AppColors.accent, width: 2)),
                onPressed: onAdd,
                child: const Text('Add'),
              ),
          ]),
        ),
      ),
    );
  }
}
