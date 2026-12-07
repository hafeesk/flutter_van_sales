import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../main.dart';
import '../services/printer.dart';
import '../services/receipt.dart';
import '../state/app_state.dart';
import 'printer_screen.dart';
import 'widgets.dart';

/// One page to preview/print, e.g. ('Invoice', invoiceBlocks(...)).
typedef PrintDoc = ({String label, List<RBlock> blocks});

List<PrintDoc> invoiceDocs(AppState s, Map<String, dynamic> doc, {String? what}) {
  final w = what ?? PrinterService.afterSale; // invoice | delivery | both
  return [
    if (w != 'delivery') (label: doc['is_return'] == true ? 'Credit note' : 'Invoice', blocks: invoiceBlocks(s, doc)),
    if (w != 'invoice') (label: 'Delivery note', blocks: deliveryNoteBlocks(s, doc)),
  ];
}

List<PrintDoc> paymentDocs(AppState s, Map<String, dynamic> doc) => [(label: 'Payment receipt', blocks: paymentBlocks(s, doc))];

/// Shows the print preview (when turned on in printer settings) and prints on
/// "Print". Returns true when something was printed.
/// With preview turned off it prints straight away (and throws on failure).
Future<bool> printWithPreview(BuildContext context, List<PrintDoc> docs, {int? copies}) async {
  if (!PrinterService.preview) {
    for (final d in docs) {
      await PrinterService.printBlocks(d.blocks, copies: copies);
    }
    return true;
  }
  final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => PrintPreviewScreen(docs: docs, copies: copies)));
  return ok == true;
}

class PrintPreviewScreen extends StatefulWidget {
  final List<PrintDoc> docs;
  final int? copies;
  const PrintPreviewScreen({super.key, required this.docs, this.copies});
  @override
  State<PrintPreviewScreen> createState() => _PrintPreviewScreenState();
}

class _PrintPreviewScreenState extends State<PrintPreviewScreen> {
  late int _copies = widget.copies ?? PrinterService.copies;
  late final Set<int> _chosen = {for (var i = 0; i < widget.docs.length; i++) i};
  int _tab = 0;
  bool _busy = false;
  final _images = <int, Future<Uint8List>>{};

  Future<Uint8List> _png(int i) => _images[i] ??= () async {
        final width = PrinterService.paperMm == 58 ? 384 : 576;
        final im = await renderReceipt(widget.docs[i].blocks, width: width);
        return Uint8List.fromList(img.encodePng(im));
      }();

  Future<void> _print() async {
    if (!PrinterService.isSetUp) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterScreen()));
      setState(() {});
      return;
    }
    setState(() => _busy = true);
    try {
      for (final i in _chosen.toList()..sort()) {
        await PrinterService.printBlocks(widget.docs[i].blocks, copies: _copies);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final docs = widget.docs;
    final paper = PrinterService.paperMm;
    final ready = PrinterService.isSetUp;
    final n = _chosen.length;
    return Scaffold(
      backgroundColor: const Color(0xFFE2E8F0),
      appBar: AppBar(
        title: const Text('Print preview', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Printer settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterScreen()));
              setState(_images.clear); // paper size may have changed
            },
          ),
        ],
      ),
      body: Column(children: [
        if (docs.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(children: [
              for (var i = 0; i < docs.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Material(
                    color: _tab == i ? Colors.white : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: _tab == i ? AppColors.accent : AppColors.line, width: _tab == i ? 2 : 1),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _tab = i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Row(children: [
                          Checkbox(
                            value: _chosen.contains(i),
                            onChanged: (v) => setState(() => v == true ? _chosen.add(i) : _chosen.remove(i)),
                          ),
                          Expanded(child: Text(docs[i].label, style: const TextStyle(fontWeight: FontWeight.w700))),
                        ]),
                      ),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        Expanded(
          child: FutureBuilder<Uint8List>(
            key: ValueKey('$_tab-${_images.length}'),
            future: _png(_tab),
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text('Could not draw preview: ${snap.error}'));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              return InteractiveViewer(
                maxScale: 4,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: paper == 58 ? 300 : 380),
                      child: Container(
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          boxShadow: [BoxShadow(color: Color(0x330F172A), blurRadius: 16, offset: Offset(0, 6))],
                        ),
                        child: Image.memory(snap.data!, fit: BoxFit.fitWidth, filterQuality: FilterQuality.medium),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
      bottomNavigationBar: BottomActions(children: [
        Row(children: [
          Text('$paper mm · ${ready ? PrinterService.name : 'no printer chosen'}',
              style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          const Spacer(),
          const Text('Copies', style: TextStyle(fontWeight: FontWeight.w600)),
          IconButton(onPressed: _copies > 1 ? () => setState(() => _copies--) : null, icon: const Icon(Icons.remove_circle_outline)),
          Text('$_copies', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          IconButton(onPressed: _copies < 5 ? () => setState(() => _copies++) : null, icon: const Icon(Icons.add_circle_outline)),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: _busy || (ready && n == 0) ? null : _print,
              icon: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : Icon(ready ? Icons.print : Icons.bluetooth_searching),
              label: Text(!ready
                  ? 'Choose printer'
                  : docs.length > 1
                      ? 'Print $n of ${docs.length}'
                      : 'Print'),
            ),
          ),
        ]),
      ]),
    );
  }
}
