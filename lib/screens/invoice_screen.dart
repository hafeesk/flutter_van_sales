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
            const SizedBox(width: 4),
            SegmentedButton<String>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.padded),
              segments: const [
                ButtonSegment(value: 'grid2', icon: Icon(Icons.grid_view_rounded, size: 18), tooltip: 'Large grid'),
                ButtonSegment(value: 'grid3', icon: Icon(Icons.apps_rounded, size: 18), tooltip: 'Compact grid'),
                ButtonSegment(value: 'list', icon: Icon(Icons.view_list_rounded, size: 18), tooltip: 'List'),
                ButtonSegment(value: 'groups', icon: Icon(Icons.category_outlined, size: 18), tooltip: 'Big group buttons'),
              ],
              selected: {s.posLayout},
              onSelectionChanged: (v) => s.posLayout = v.first,
            ),
          ]),
        ),
        // ---------- option B: big group buttons, then that group's items ----------
        if (s.posLayout == 'groups')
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
          )
        else
        // ---------- item groups (side rail with pictures) + items ----------
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _GroupRail(
                groups: ['All', ...groupNames],
                selected: q.isNotEmpty ? '' : group,
                count: (g) => g == 'All' ? sellable.length : sellable.where((i) => i['item_group'] == g).length,
                inCart: (g) => s.cart.entries
                    .where((e) => g == 'All' || s.item(e.key)?['item_group'] == g)
                    .fold<double>(0, (a, e) => a + e.value)
                    .round(),
                onTap: (g) => setState(() {
                  group = g;
                  if (q.isNotEmpty) {
                    q = '';
                    _search.clear();
                  }
                }),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: q.isNotEmpty ? 'Search results' : (group == 'All' ? 'All items' : group),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      TextSpan(text: '  · ${shown.length} items', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted)),
                    ])),
                  ),
                  Expanded(
                    child: shown.isEmpty
                        ? const Center(child: Text('No items on the van for this filter', style: TextStyle(color: AppColors.muted)))
                        : switch (s.posLayout) {
                            'list' => ListView.separated(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                                itemCount: shown.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 6),
                                itemBuilder: (_, i) => _ListRow(item: shown[i], onAdd: () => _add(s, shown[i]['item_code'])),
                              ),
                            'grid3' => GridView.builder(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 130, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.62),
                                itemCount: shown.length,
                                itemBuilder: (_, i) => _Card(item: shown[i], compact: true, onAdd: () => _add(s, shown[i]['item_code'])),
                              ),
                            _ => GridView.builder(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 200, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.7),
                                itemCount: shown.length,
                                itemBuilder: (_, i) => _Card(item: shown[i], compact: false, onAdd: () => _add(s, shown[i]['item_code'])),
                              ),
                          },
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
        Text(fmtQty(qty), style: const TextStyle(fontWeight: FontWeight.w700)),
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
                    child: Text(fmtQty(qty), style: TextStyle(fontSize: compact ? 11 : 12, fontWeight: FontWeight.w700, color: Colors.white)),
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
    final stock = Text('${fmtQty(s.onVan(code))} on van · $code',
        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: left <= s.lowStockAt ? AppColors.warn : AppColors.muted));

    return Material(
      color: qty > 0 ? AppColors.accentBg : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onAdd,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ItemPicture(item: item, width: 52, height: 52, radius: BorderRadius.circular(12)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item['item_name'] ?? code, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                Text(s.money(s.priceOf(code)), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                stock,
              ]),
            ),
            qty > 0
                ? _Stepper(code: code, onAdd: onAdd)
                : OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(72, 48), side: const BorderSide(color: AppColors.accent, width: 2)),
                    onPressed: onAdd,
                    child: const Text('Add'),
                  ),
          ]),
        ),
      ),
    );
  }
}

/// Item groups down the left side, each with the picture attached to the
/// Item Group in ERPNext (coloured initials when it has none).
class _GroupRail extends StatelessWidget {
  final List<String> groups;
  final String selected;
  final int Function(String) count, inCart;
  final ValueChanged<String> onTap;
  const _GroupRail({required this.groups, required this.selected, required this.count, required this.inCart, required this.onTap});

  static const _tints = [
    (Color(0xFFDBEAFE), Color(0xFF1D4ED8)),
    (Color(0xFFFEF3C7), Color(0xFF92400E)),
    (Color(0xFFD1FAE5), Color(0xFF047857)),
    (Color(0xFFFCE7F3), Color(0xFF9D174D)),
    (Color(0xFFEDE9FE), Color(0xFF5B21B6)),
  ];

  Widget _initials(String g, double size) {
    final (bg, fg) = _tints[g.hashCode.abs() % _tints.length];
    final words = g.replaceAll('&', ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      alignment: Alignment.center,
      child: Text(words.map((w) => w[0].toUpperCase()).join(), style: TextStyle(fontSize: size * 0.34, fontWeight: FontWeight.w800, color: fg)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final wide = MediaQuery.of(context).size.width >= 600;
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
          final img = g == 'All' ? '' : s.groupImage(g);
          final n = inCart(g);
          final picture = g == 'All'
              ? Container(
                  width: pic,
                  height: pic,
                  decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(16)),
                  child: const Icon(Icons.apps_rounded, color: Colors.white, size: 26),
                )
              : img.isEmpty
                  ? _initials(g, pic)
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: CachedNetworkImage(
                        imageUrl: img,
                        httpHeaders: s.imageHeaders,
                        width: pic,
                        height: pic,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(width: pic, height: pic, color: const Color(0xFFF3F4F6)),
                        errorWidget: (_, __, ___) => _initials(g, pic),
                      ),
                    );
          return Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Material(
              color: on ? AppColors.accentBg : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onTap(g),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: Column(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      picture,
                      if (n > 0 && g != 'All')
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
                      g == 'All' ? 'All items' : g,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: wide ? 13 : 11.5, height: 1.15, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? const Color(0xFF1D4ED8) : AppColors.muted),
                    ),
                    Text('${count(g)}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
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

/// Option B, step 1: a big picture button for every item group.
class _GroupPicker extends StatelessWidget {
  final List<String> groups;
  final int Function(String) count, inCart;
  final ValueChanged<String> onTap;
  const _GroupPicker({required this.groups, required this.count, required this.inCart, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final wide = MediaQuery.of(context).size.width >= 600;
    return ListView(padding: const EdgeInsets.fromLTRB(12, 14, 12, 16), children: [
      const Text('What are you selling?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      const Text('Tap a group', style: TextStyle(fontSize: 14, color: AppColors.muted)),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: wide ? 4 : 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.05,
        children: [
          for (final g in groups)
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: inCart(g) > 0 ? AppColors.accent : Colors.white, width: 3),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onTap(g),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: LayoutBuilder(builder: (_, c) => groupPicture(s, g, c.maxWidth, 14, height: c.maxHeight))),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(g, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                          Text('${count(g)} items', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      if (inCart(g) > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(999)),
                          child: Text('${inCart(g)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                        )
                      else
                        const Icon(Icons.chevron_right, color: AppColors.muted),
                    ]),
                  ]),
                ),
              ),
            ),
        ],
      ),
    ]);
  }
}

/// Option B, step 2: one item per row with big − / + buttons.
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
