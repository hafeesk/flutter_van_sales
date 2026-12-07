import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../main.dart';
import '../services/printer.dart';
import '../state/app_state.dart';
import 'widgets.dart';

/// Choose the paired Bluetooth printer, paper width, auto-print and copies.
class PrinterScreen extends StatefulWidget {
  const PrinterScreen({super.key});
  @override
  State<PrinterScreen> createState() => _PrinterScreenState();
}

class _PrinterScreenState extends State<PrinterScreen> {
  late Future<List<BluetoothInfo>> _devices;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _devices = PrinterService.paired();
  }

  Future<void> _test(AppState s) async {
    setState(() => _testing = true);
    try {
      await PrinterService.testPrint(s);
      if (mounted) toast(context, 'Test page sent to ${PrinterService.name}');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Printer')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Paired printers', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('Pair the printer once in Android Settings › Bluetooth, then choose it here.',
            style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 8),
        FutureBuilder<List<BluetoothInfo>>(
          future: _devices,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) {
              return Card(
                child: ListTile(
                  title: Text(snap.error.toString()),
                  trailing: TextButton(onPressed: () => setState(() => _devices = PrinterService.paired()), child: const Text('Retry')),
                ),
              );
            }
            final list = snap.data!;
            if (list.isEmpty) {
              return Card(
                child: ListTile(
                  title: const Text('No paired devices'),
                  trailing: TextButton(onPressed: () => setState(() => _devices = PrinterService.paired()), child: const Text('Refresh')),
                ),
              );
            }
            return Card(
              child: Column(
                children: list
                    .map((d) => RadioListTile<String>(
                          value: d.macAdress,
                          groupValue: PrinterService.mac,
                          title: Text(d.name),
                          subtitle: Text(d.macAdress),
                          onChanged: (v) async {
                            await PrinterService.save(mac: d.macAdress, name: d.name);
                            setState(() {});
                          },
                        ))
                    .toList(),
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        const Text('Paper width', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 80, label: Text('80 mm (3")')),
            ButtonSegment(value: 58, label: Text('58 mm (2")')),
          ],
          selected: {PrinterService.paperMm},
          onSelectionChanged: (v) async {
            await PrinterService.save(paperMm: v.first);
            setState(() {});
          },
        ),
        const SizedBox(height: 16),
        const Text('What to print after a sale', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'invoice', label: Text('Invoice')),
            ButtonSegment(value: 'delivery', label: Text('Delivery note')),
            ButtonSegment(value: 'both', label: Text('Both')),
          ],
          selected: {PrinterService.afterSale},
          onSelectionChanged: (v) async {
            await PrinterService.save(afterSale: v.first);
            setState(() {});
          },
        ),
        const SizedBox(height: 4),
        const Text('Delivery note = items and quantities, no prices, with "received by" and signature lines.',
            style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 16),
        Card(
          child: Column(children: [
            SwitchListTile(
              title: const Text('Show preview before printing'),
              subtitle: const Text('See the invoice, delivery note or receipt first, then tap Print'),
              value: PrinterService.preview,
              onChanged: (v) async {
                await PrinterService.save(preview: v);
                setState(() {});
              },
            ),
            SwitchListTile(
              title: const Text('Print after each sale'),
              subtitle: Text(PrinterService.preview ? 'Opens the preview when the sale is saved' : 'Prints automatically when the sale is saved'),
              value: PrinterService.autoPrint,
              onChanged: (v) async {
                await PrinterService.save(autoPrint: v);
                setState(() {});
              },
            ),
            ListTile(
              title: const Text('Copies'),
              subtitle: const Text('e.g. 2 = customer copy + van copy'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Fewer copies',
                  onPressed: PrinterService.copies > 1
                      ? () async {
                          await PrinterService.save(copies: PrinterService.copies - 1);
                          setState(() {});
                        }
                      : null,
                  icon: const Icon(Icons.remove),
                ),
                Text('${PrinterService.copies}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                IconButton(
                  tooltip: 'More copies',
                  onPressed: PrinterService.copies < 3
                      ? () async {
                          await PrinterService.save(copies: PrinterService.copies + 1);
                          setState(() {});
                        }
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _testing || !PrinterService.isSetUp ? null : () => _test(s),
          icon: _testing ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.print),
          label: const Text('Test print'),
        ),
      ]),
    );
  }
}
