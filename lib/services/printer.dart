import 'dart:math';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:image/image.dart' as img;
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../data/erpnext_client.dart';
import '../data/local_store.dart';
import '../state/app_state.dart';
import 'receipt.dart';

/// Bluetooth ESC/POS printing (Epson TM-P80II, Rongta, Xprinter, …).
/// Settings live on the phone: printer, paper width, auto-print, copies.
class PrinterService {
  static String get mac => LocalStore.settings.get('printerMac', defaultValue: '') as String;
  static String get name => LocalStore.settings.get('printerName', defaultValue: '') as String;
  static int get paperMm => LocalStore.settings.get('paperMm', defaultValue: 80) as int;
  static bool get autoPrint => LocalStore.settings.get('autoPrint', defaultValue: true) as bool;
  static int get copies => LocalStore.settings.get('copies', defaultValue: 1) as int;
  /// What prints automatically after a sale: invoice | delivery | both
  static String get afterSale => LocalStore.settings.get('afterSale', defaultValue: 'invoice') as String;
  static bool get isSetUp => mac.isNotEmpty;
  /// Show a preview screen before printing (default on).
  static bool get preview => LocalStore.settings.get('printPreview', defaultValue: true) as bool;

  static Future<void> save({String? mac, String? name, int? paperMm, bool? autoPrint, int? copies, String? afterSale, bool? preview}) async {
    final s = LocalStore.settings;
    if (mac != null) await s.put('printerMac', mac);
    if (name != null) await s.put('printerName', name);
    if (paperMm != null) await s.put('paperMm', paperMm);
    if (autoPrint != null) await s.put('autoPrint', autoPrint);
    if (copies != null) await s.put('copies', copies);
    if (afterSale != null) await s.put('afterSale', afterSale);
    if (preview != null) await s.put('printPreview', preview);
  }

  /// Android 12+ needs "Nearby devices" permission for Bluetooth.
  static Future<void> ensurePermissions() async {
    final res = await [Permission.bluetoothConnect, Permission.bluetoothScan].request();
    if (res.values.any((r) => r.isPermanentlyDenied)) {
      throw ErpException('Allow "Nearby devices" for Van Sales in Android Settings › Apps to use the printer.');
    }
  }

  /// Printers already paired in Android Bluetooth settings.
  static Future<List<BluetoothInfo>> paired() async {
    await ensurePermissions();
    if (!await PrintBluetoothThermal.bluetoothEnabled) throw ErpException('Turn on Bluetooth first.');
    return PrintBluetoothThermal.pairedBluetooths;
  }

  static Future<void> _send(List<int> bytes) async {
    if (!isSetUp) throw ErpException('Choose a printer first (⋮ › Printer).');
    await ensurePermissions();
    if (!await PrintBluetoothThermal.bluetoothEnabled) throw ErpException('Turn on Bluetooth to print.');
    if (!await PrintBluetoothThermal.connectionStatus) {
      final ok = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      if (!ok) throw ErpException('Cannot connect to $name. Is it on and in range?');
    }
    final ok = await PrintBluetoothThermal.writeBytes(bytes);
    if (!ok) throw ErpException('Printing failed. Check paper and battery.');
  }

  /// Renders [blocks] as a bitmap and prints it [copies] times.
  static Future<void> printBlocks(List<RBlock> blocks, {int? copies}) async {
    final width = paperMm == 58 ? 384 : 576;
    final receipt = await renderReceipt(blocks, width: width);
    final profile = await CapabilityProfile.load();
    final gen = Generator(paperMm == 58 ? PaperSize.mm58 : PaperSize.mm80, profile);

    // send in slices: some printers drop very tall raster images
    final body = <int>[];
    for (var y = 0; y < receipt.height; y += 240) {
      final slice = img.copyCrop(receipt, x: 0, y: y, width: receipt.width, height: min(240, receipt.height - y));
      body.addAll(gen.imageRaster(slice, align: PosAlign.center));
    }
    final bytes = <int>[...gen.reset()];
    for (var i = 0; i < (copies ?? PrinterService.copies); i++) {
      bytes
        ..addAll(body)
        ..addAll(gen.feed(3))
        ..addAll(gen.cut());
    }
    await _send(bytes);
  }

  static Future<void> printInvoice(AppState s, Map<String, dynamic> doc, {int? copies}) =>
      printBlocks(invoiceBlocks(s, doc), copies: copies);

  static Future<void> printDeliveryNote(AppState s, Map<String, dynamic> doc, {int? copies}) =>
      printBlocks(deliveryNoteBlocks(s, doc), copies: copies);

  /// What the driver chose to print after each sale (invoice, delivery note or both).
  static Future<void> printAfterSale(AppState s, Map<String, dynamic> doc, {int? copies}) async {
    if (afterSale != 'delivery') await printInvoice(s, doc, copies: copies);
    if (afterSale != 'invoice') await printDeliveryNote(s, doc, copies: copies);
  }

  static Future<void> printPaymentReceipt(AppState s, Map<String, dynamic> doc, {int? copies}) =>
      printBlocks(paymentBlocks(s, doc), copies: copies);

  static Future<void> testPrint(AppState s) => printBlocks(testBlocks(s, name), copies: 1);
}
