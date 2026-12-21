import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart' show DateFormat;

import '../data/local_store.dart';
import '../state/app_state.dart';

/// A receipt is a list of simple blocks, drawn with Flutter's own text engine
/// onto a bitmap. Printing the bitmap (instead of text commands) means Arabic
/// shaping, right-to-left text and any font work on every ESC/POS printer.
sealed class RBlock {}

class RText extends RBlock {
  final String text;
  final double scale;
  final bool bold;
  final TextAlign align;
  RText(this.text, {this.scale = 1, this.bold = false, this.align = TextAlign.center});
}

class RRow extends RBlock {
  final String left, right;
  final double scale;
  final bool bold;
  RRow(this.left, this.right, {this.scale = 1, this.bold = false});
}

class RItem extends RBlock {
  final String name, detail, amount;
  final double nameScale;
  RItem(this.name, this.detail, this.amount, {this.nameScale = 1});
}

class RRule extends RBlock {
  final bool dashed;
  RRule({this.dashed = false});
}

/// Several columns on one line. [flex] sets each column's share of the width,
/// [align] each column's alignment (left/center/right). Long text is cut.
class RCols extends RBlock {
  final List<String> cells;
  final List<int> flex;
  final List<TextAlign> align;
  final double scale;
  final bool bold;
  /// Optional size per column (overrides [scale] for that column).
  final List<double>? scales;
  /// Columns whose text wraps onto more lines instead of being cut.
  final Set<int> wrap;
  RCols(this.cells, this.flex, this.align, {this.scale = 1, this.bold = false, this.scales, this.wrap = const {}});
}

class RGap extends RBlock {
  final double lines;
  RGap([this.lines = 1]);
}

final _arabic = RegExp(r'[؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿]');
TextDirection _dir(String s) => _arabic.hasMatch(s) ? TextDirection.rtl : TextDirection.ltr;

/// Draws [blocks] into a black-and-white bitmap [width] dots wide
/// (576 for 80mm paper, 384 for 58mm).
Future<img.Image> renderReceipt(List<RBlock> blocks, {int width = 576}) async {
  final pad = width * 0.02;
  final w = width - pad * 2;
  final base = width / 24; // ~24px on 80mm, ~16px on 58mm

  TextPainter tp(String text, double scale, bool bold, TextAlign align, double maxW, {int? maxLines}) {
    final p = TextPainter(
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '',
      text: TextSpan(
        text: text,
        style: TextStyle(color: const Color(0xFF000000), fontSize: base * scale, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, height: 1.25),
      ),
      textAlign: align,
      textDirection: _dir(text),
    );
    p.layout(minWidth: align == TextAlign.left ? 0 : maxW, maxWidth: maxW);
    return p;
  }

  // ---- pass 1: lay out everything and measure height ----
  final ops = <void Function(Canvas c, double y)>[];
  final heights = <double>[];
  for (final b in blocks) {
    switch (b) {
      case RText():
        final p = tp(b.text, b.scale, b.bold, b.align, w);
        ops.add((c, y) => p.paint(c, Offset(pad, y)));
        heights.add(p.height);
      case RRow():
        final r = tp(b.right, b.scale, b.bold, TextAlign.left, w * 0.5);
        final l = tp(b.left, b.scale, b.bold, TextAlign.left, w - r.width - base);
        ops.add((c, y) {
          l.paint(c, Offset(pad, y));
          r.paint(c, Offset(pad + w - r.width, y));
        });
        heights.add(l.height > r.height ? l.height : r.height);
      case RItem():
        final n = tp(b.name, b.nameScale, true, TextAlign.left, w);
        final a = tp(b.amount, 1, false, TextAlign.left, w * 0.5);
        final d = tp(b.detail, 0.9, false, TextAlign.left, w - a.width - base);
        ops.add((c, y) {
          n.paint(c, Offset(pad, y));
          d.paint(c, Offset(pad, y + n.height));
          a.paint(c, Offset(pad + w - a.width, y + n.height));
        });
        heights.add(n.height + d.height + base * 0.2);
      case RCols():
        final total = b.flex.fold<int>(0, (a, f) => a + f);
        final gap = base * 0.3;
        final cells = <(TextPainter, double, double)>[]; // painter, x, cell width
        var x = pad;
        for (var i = 0; i < b.cells.length; i++) {
          final cw = w * b.flex[i] / total;
          final p = tp(b.cells[i], b.scales?[i] ?? b.scale, b.bold, b.align[i], cw - gap, maxLines: b.wrap.contains(i) ? null : 1);
          cells.add((p, x, cw));
          x += cw;
        }
        final rowH = cells.fold(0.0, (a, e) => a > e.$1.height ? a : e.$1.height);
        ops.add((c, y) {
          for (final (p, cx, cw) in cells) {
            final dx = switch (p.textAlign) { TextAlign.right => cx + cw - p.width, TextAlign.center => cx + (cw - p.width) / 2, _ => cx };
            // smaller cells sit on the same baseline area as the bigger ones
            // wrapped rows: everything starts at the top line; otherwise share a baseline area
            p.paint(c, Offset(p.textAlign == TextAlign.left ? cx : dx, b.wrap.isEmpty ? y + (rowH - p.height) : y));
          }
        });
        heights.add(cells.fold(0.0, (a, e) => a > e.$1.height ? a : e.$1.height));
      case RRule():
        final paint = Paint()
          ..color = const Color(0xFF000000)
          ..strokeWidth = 2;
        ops.add((c, y) {
          final ly = y + base * 0.4;
          if (!b.dashed) return c.drawLine(Offset(pad, ly), Offset(pad + w, ly), paint);
          for (var dx = pad; dx < pad + w; dx += base * 0.6) {
            c.drawLine(Offset(dx, ly), Offset((dx + base * 0.35).clamp(0, pad + w), ly), paint);
          }
        });
        heights.add(base * 0.8);
      case RGap():
        ops.add((_, __) {});
        heights.add(base * b.lines);
    }
  }
  final height = (heights.fold(0.0, (a, h) => a + h) + pad * 2).ceil();

  // ---- pass 2: paint ----
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  canvas.drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = const Color(0xFFFFFFFF));
  var y = pad;
  for (var i = 0; i < ops.length; i++) {
    ops[i](canvas, y);
    y += heights[i];
  }
  final picture = rec.endRecording();
  final uiImage = await picture.toImage(width, height);
  final data = await uiImage.toByteData(format: ui.ImageByteFormat.rawRgba);
  return img.Image.fromBytes(width: width, height: height, bytes: data!.buffer, numChannels: 4);
}

/// Tax invoice in the supermarket-receipt style: header, columns
/// DESCRIPTION / QTY / PRICE / TOTAL with VAT per line, settlement and a
/// tax details box.
List<RBlock> invoiceBlocks(AppState s, Map<String, dynamic> doc) {
  final p = s.profile;
  final created = DateTime.tryParse((doc['created'] ?? '').toString()) ?? DateTime.now();
  final number = (doc['name'] ?? '').toString().isNotEmpty
      ? doc['name'].toString()
      : 'VS-${doc['localId'].toString().substring(0, 8).toUpperCase()}';
  final lines = (doc['lines'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  final footer = (p['receipt_footer'] ?? '').toString().trim();
  final rate = s.taxRate;
  final pct = rate.toStringAsFixed(rate % 1 == 0 ? 0 : 2);
  final ret = doc['is_return'] == true;
  String q(num v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2);
  final phone = (p['company_phone'] ?? '').toString(), address = (p['company_address'] ?? '').toString();
  final trn = (p['company_tax_id'] ?? '').toString();
  final cust = s.customer(doc['customer']?.toString() ?? '');
  final custTrn = (cust?['tax_id'] ?? '').toString();

  // what was paid for it (payment saved with the sale), else cash / credit
  final pays = s.localDocs
      .where((d) => d['kind'] == 'payment' && LocalStore.list(d['allocations']).any((a) => a['ref'] == 'local:${doc['localId']}'))
      .toList();
  final grand = (doc['grand'] as num).toDouble(), net = (doc['net'] as num).toDouble(), tax = (doc['tax'] as num).toDouble();
  final paid = pays.isNotEmpty ? pays.fold<double>(0, (a, d) => a + (d['amount'] as num)) : (doc['on_credit'] == true ? 0.0 : grand);
  final settlement = doc['on_credit'] == true && pays.isEmpty
      ? 'CREDIT'
      : pays.isNotEmpty
          ? pays.map((d) => d['mode'].toString().toUpperCase()).toSet().join(' + ')
          : 'CASH';
  final totalQty = lines.fold<num>(0, (a, l) => a + (l['qty'] as num));

  const l = TextAlign.left, rt = TextAlign.right, c = TextAlign.center;
  List<RBlock> lineBlocks(Map<String, dynamic> ln) {
      final amount = (ln['amount'] as num).toDouble();
      final vat = s.round(amount * rate / 100);
      final code = ln['item_code'].toString();
      final barcode = s.barcodes.entries.where((e) => e.value == code).map((e) => e.key).firstOrNull ?? code;
      return <RBlock>[
        RCols([(ln['item_name'] ?? code).toString().toUpperCase(), q(ln['qty'] as num), s.money(ln['rate'] as num), s.money(amount + vat)],
            [10, 3, 4, 4], [l, c, rt, rt], scales: const [0.8, 1, 1, 1], wrap: const {0}),
        RCols([barcode, rate > 0 ? 'VAT@$pct% (${s.money(vat)})' : '', ''], [10, 7, 4], [l, l, rt], scale: 0.95),
      ];
  }

  return [
    RText(s.company.toUpperCase(), scale: 1.3, bold: true),
    if (address.isNotEmpty || phone.isNotEmpty) RText([address, if (phone.isNotEmpty) 'PH: $phone'].where((x) => x.isNotEmpty).join('   '), scale: 0.95),
    if (trn.isNotEmpty) ...[RGap(0.3), RText('TRN : $trn', scale: 0.95)],
    RRule(dashed: true),
    RCols([ret ? 'Credit Note' : 'Tax Invoice', ret ? 'إشعار دائن' : 'فاتورة ضريبية'], [1, 1], [l, rt], scale: 1.6, bold: true),
    if (AppState.isVoid(doc)) RText('*** ${doc['erp_status'].toString().toUpperCase()} ***', bold: true),
    if (doc['draft'] == true) RText('*** DRAFT — NOT SUBMITTED ***', bold: true),
    RRule(dashed: true),
    RCols(['BILL # $number', DateFormat('dd/MMM/yyyy - h:mm:ss a').format(created)], [1, 1], [l, rt], scale: 0.95),
    RCols(['VAN : ${p['name'] ?? s.posProfile}', 'SALESMAN : ${(doc['user'] ?? s.user).toString().split('@').first.toUpperCase()}'], [1, 1], [l, rt], scale: 0.95),
    RCols(['CUSTOMER : ${s.customerName(doc['customer'])}'], [1], [l], scale: 0.95),
    if (custTrn.isNotEmpty) RCols(['CUSTOMER TRN : $custTrn'], [1], [l], scale: 0.95),
    if ((doc['vehicle_no'] ?? '').toString().isNotEmpty)
      RCols(['VEHICLE : ${[doc['vehicle_no'], doc['vehicle_type']].where((x) => x != null && '$x'.isNotEmpty).join(' · ')}'], [1], [l], scale: 1.0, bold: true),
    if ((doc['washer'] ?? '').toString().isNotEmpty) RCols(['WASHED BY : ${doc['washer']}'], [1], [l], scale: 0.9),
    if ((doc['einv_document_id'] ?? '').toString().isNotEmpty) RCols(['E-INVOICE ID : ${doc['einv_document_id']}'], [1], [l], scale: 0.9),
    RRule(dashed: true),
    RCols(['DESCRIPTION', 'QTY', 'PRICE', 'TOTAL'], [10, 3, 4, 4], [l, c, rt, rt], scale: 0.95, bold: true),
    RRule(dashed: true),
    for (final ln in lines) ...lineBlocks(ln),
    RRule(dashed: true),
    RCols(['TOTAL :', s.money(grand)], [1, 1], [l, rt], scale: 1.15, bold: true),
    RCols(['SETTLEMENT : $settlement'], [1], [l]),
    RCols(['ITEMS : ${lines.length}', 'BILL AMOUNT :', s.money(grand)], [8, 9, 4], [l, l, rt]),
    RCols(['QTY : ${q(totalQty)}', 'PAID AMOUNT :', s.money(paid)], [8, 9, 4], [l, l, rt]),
    RCols(['', 'BAL. AMOUNT :', s.money(grand - paid < 0 ? 0 : grand - paid)], [8, 9, 4], [l, l, rt]),
    RRule(dashed: true),
    RText('Tax Details', scale: 1.25, bold: true),
    RRule(dashed: true),
    RCols(['Taxable Amount', 'Tax Amount', 'Bill Amount'], [1, 1, 1], [c, c, c], scale: 0.95),
    RCols([s.money(net), s.money(tax), s.money(grand)], [1, 1, 1], [c, c, c], scale: 1.3),
    RRule(dashed: true),
    if (footer.isNotEmpty) RText(footer, scale: 0.95),
    RText('Thank You .....Visit Again.....', scale: 0.95),
    RGap(0.5),
  ];
}

/// Delivery note: what was handed over (items and quantities, no prices),
/// with "received by" and signature lines for the customer.
List<RBlock> deliveryNoteBlocks(AppState s, Map<String, dynamic> doc) {
  final p = s.profile;
  final created = DateTime.tryParse((doc['created'] ?? '').toString()) ?? DateTime.now();
  final ref = (doc['name'] ?? '').toString().isNotEmpty
      ? doc['name'].toString()
      : 'VS-${doc['localId'].toString().substring(0, 8).toUpperCase()} (pending sync)';
  final lines = (doc['lines'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  String fmt(num q) => q.toStringAsFixed(q % 1 == 0 ? 0 : 2);
  final totalQty = lines.fold<num>(0, (a, l) => a + (l['qty'] as num));
  return [
    RText(s.company, scale: 1.35, bold: true),
    if ((p['company_phone'] ?? '').toString().isNotEmpty) RText('Tel ${p['company_phone']}', scale: 0.9),
    RGap(0.4),
    RText('DELIVERY NOTE  ·  إشعار تسليم', bold: true, scale: 1.1),
    RRule(),
    RRow('Invoice ref', ref),
    RRow('Date', DateFormat('dd-MM-yyyy HH:mm').format(created)),
    RRow('Customer', s.customerName(doc['customer'])),
    RRow('Delivered by', (doc['user'] ?? s.user).toString()),
    RRow('Van', (p['name'] ?? s.posProfile).toString()),
    RRule(),
    RRow('Item', 'Qty', bold: true),
    for (final l in lines)
      RItem(
        (l['item_name'] ?? l['item_code']).toString(),
        '${l['item_code']}',
        '${fmt(l['qty'] as num)} ${s.item(l['item_code'].toString())?['uom'] ?? ''}'.trim(),
        nameScale: 0.8,
      ),
    RRule(),
    RRow('Total items', '${lines.length} lines · ${fmt(totalQty)} units', bold: true),
    RRule(),
    RText('Received the above goods in good condition', scale: 0.9),
    RText('استلمت البضاعة أعلاه بحالة جيدة', scale: 0.9),
    RGap(1.2),
    RRow('Received by', '____________________'),
    RGap(1.2),
    RRow('Signature / stamp', '_______________'),
    RGap(0.8),
  ];
}

/// Payment receipt for money collected from a customer.
List<RBlock> paymentBlocks(AppState s, Map<String, dynamic> doc) {
  final p = s.profile;
  final created = DateTime.tryParse((doc['created'] ?? '').toString()) ?? DateTime.now();
  final number = (doc['name'] ?? '').toString().isNotEmpty
      ? doc['name'].toString()
      : 'PAY-${doc['localId'].toString().substring(0, 8).toUpperCase()} (pending sync)';
  final allocs = (doc['allocations'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  final amount = (doc['amount'] as num).toDouble();
  final before = (doc['balance_before'] as num?)?.toDouble();
  final ref = (doc['reference_no'] ?? '').toString();
  final applied = allocs.fold<double>(0, (a, r) => a + (r['amount'] as num).toDouble());
  return [
    RText(s.company, scale: 1.35, bold: true),
    if ((p['company_phone'] ?? '').toString().isNotEmpty) RText('Tel ${p['company_phone']}', scale: 0.9),
    RGap(0.4),
    RText('PAYMENT RECEIPT  ·  إيصال استلام', bold: true, scale: 1.1),
    RRule(),
    RRow('Receipt', number),
    RRow('Date', DateFormat('dd-MM-yyyy HH:mm').format(created)),
    RRow('Customer', s.customerName(doc['customer'])),
    RRow('Paid by', doc['mode'].toString()),
    if (ref.isNotEmpty) RRow('Reference', ref),
    RRule(),
    if (allocs.isNotEmpty) ...[
      RRow('Applied to', 'Amount', bold: true),
      for (final a in allocs) RRow(a['label']?.toString() ?? a['ref'].toString(), s.money(a['amount'] as num)),
      RRule(),
    ],
    RRow('RECEIVED ${s.currency}', s.money(amount), scale: 1.4, bold: true),
    if (allocs.isEmpty) RRow('Applied as', 'On account / advance'),
    if (allocs.isNotEmpty && amount - applied > 0.0005) RRow('Advance on account', s.money(amount - applied)),
    if (before != null) RRow('Invoices still open', s.money((before - applied) < 0 ? 0 : before - applied)),
    RRule(),
    RRow('Received by', (doc['user'] ?? s.user).toString()),
    RGap(1.2),
    RRow('Signature', '____________________'),
    RGap(0.5),
    RText('Thank you  ·  شكراً لكم', scale: 0.95),
    RGap(0.5),
  ];
}

/// Short sample used by "Test print" in printer settings.
List<RBlock> testBlocks(AppState s, String printerName) => [
      RText(s.company.isEmpty ? 'Van Sales' : s.company, scale: 1.3, bold: true),
      RText('Printer test · اختبار الطابعة', bold: true),
      RRule(),
      RRow('Printer', printerName),
      RRow('Date', DateFormat('dd-MM-yyyy HH:mm').format(DateTime.now())),
      RRow('Arabic', 'مرحباً'),
      RRule(),
      RText('If you can read this, printing works.', scale: 0.9),
      RGap(0.5),
    ];
