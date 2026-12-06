import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart' show DateFormat;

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
  RItem(this.name, this.detail, this.amount);
}

class RRule extends RBlock {}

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

  TextPainter tp(String text, double scale, bool bold, TextAlign align, double maxW) {
    final p = TextPainter(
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
        final n = tp(b.name, 1, true, TextAlign.left, w);
        final a = tp(b.amount, 1, false, TextAlign.left, w * 0.5);
        final d = tp(b.detail, 0.9, false, TextAlign.left, w - a.width - base);
        ops.add((c, y) {
          n.paint(c, Offset(pad, y));
          d.paint(c, Offset(pad, y + n.height));
          a.paint(c, Offset(pad + w - a.width, y + n.height));
        });
        heights.add(n.height + d.height + base * 0.2);
      case RRule():
        ops.add((c, y) => c.drawLine(
              Offset(pad, y + base * 0.4),
              Offset(pad + w, y + base * 0.4),
              Paint()
                ..color = const Color(0xFF000000)
                ..strokeWidth = 2,
            ));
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

/// Receipt layout for a POS invoice saved on the phone.
List<RBlock> invoiceBlocks(AppState s, Map<String, dynamic> doc) {
  final p = s.profile;
  final created = DateTime.tryParse((doc['created'] ?? '').toString()) ?? DateTime.now();
  final number = (doc['name'] ?? '').toString().isNotEmpty
      ? doc['name'].toString()
      : 'VS-${doc['localId'].toString().substring(0, 8).toUpperCase()} (pending sync)';
  final lines = (doc['lines'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  final footer = (p['receipt_footer'] ?? '').toString().trim();
  final rate = s.taxRate;

  return [
    RText(s.company, scale: 1.35, bold: true),
    if ((p['company_tax_id'] ?? '').toString().isNotEmpty) RText('VATIN ${p['company_tax_id']}', scale: 0.9),
    if ((p['company_phone'] ?? '').toString().isNotEmpty) RText('Tel ${p['company_phone']}', scale: 0.9),
    RGap(0.4),
    doc['is_return'] == true
        ? RText('CREDIT NOTE  ·  إشعار دائن', bold: true, scale: 1.1)
        : RText('TAX INVOICE  ·  فاتورة ضريبية', bold: true, scale: 1.1),
    if (doc['erp_status'] == 'Cancelled') RText('*** CANCELLED ***', bold: true),
    RRule(),
    RRow('Invoice', number),
    RRow('Date', DateFormat('dd-MM-yyyy HH:mm').format(created)),
    RRow('Customer', s.customerName(doc['customer'])),
    RRow('Salesman', (doc['user'] ?? s.user).toString()),
    RRow('Van', (p['name'] ?? s.posProfile).toString()),
    RRow('Terms', doc['on_credit'] == true ? 'Credit' : 'Cash'),
    RRule(),
    RRow('Item', 'Amount', bold: true),
    for (final l in lines)
      RItem(
        (l['item_name'] ?? l['item_code']).toString(),
        '${(l['qty'] as num).toStringAsFixed((l['qty'] as num) % 1 == 0 ? 0 : 2)} x ${s.money(l['rate'] as num)}',
        s.money(l['amount'] as num),
      ),
    RRule(),
    RRow('Net total', s.money(doc['net'] as num)),
    if (rate > 0) RRow('VAT ${rate.toStringAsFixed(rate % 1 == 0 ? 0 : 2)}%', s.money(doc['tax'] as num)),
    RRow('TOTAL ${s.currency}', s.money(doc['grand'] as num), scale: 1.4, bold: true),
    RRule(),
    RText(footer.isNotEmpty ? footer : 'Thank you for your business\nشكراً لتعاملكم معنا', scale: 0.95),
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
