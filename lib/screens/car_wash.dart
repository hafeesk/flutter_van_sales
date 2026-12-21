import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../state/app_state.dart';
import 'invoice_screen.dart';
import 'sale_flow.dart';
import 'widgets.dart';

/// Car wash: a new wash goes straight to the services for the walk-in
/// customer (the POS Profile's Customer); without one, pick the customer.
void startWash(BuildContext context) {
  if (!licenseAllows(context)) return;
  final s = context.read<AppState>();
  s.clearCart();
  if (s.walkinCustomer.isEmpty) {
    startSale(context);
    return;
  }
  s.selectCustomer(s.walkinCustomer);
  Navigator.push(context, MaterialPageRoute(builder: (_) => const ItemsStep()));
}

/// Plate number (required), vehicle type and washer for the sale being made.
class VehicleCard extends StatefulWidget {
  const VehicleCard({super.key});
  @override
  State<VehicleCard> createState() => _VehicleCardState();
}

class _VehicleCardState extends State<VehicleCard> {
  late final TextEditingController plate;

  @override
  void initState() {
    super.initState();
    plate = TextEditingController(text: context.read<AppState>().cartVehicleNo);
  }

  @override
  void dispose() {
    plate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final missing = s.cartVehicleNo.trim().length < 2;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.directions_car_outlined, color: AppColors.accent),
          const SizedBox(width: 8),
          const Expanded(child: Text('Vehicle', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          TextButton.icon(
            onPressed: missing ? null : () => showVehicleHistory(context, s.cartVehicleNo),
            icon: const Icon(Icons.history, size: 18),
            label: const Text('Last washes'),
          ),
        ]),
        const SizedBox(height: 6),
        TextField(
          controller: plate,
          textCapitalization: TextCapitalization.characters,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 1.5),
          decoration: InputDecoration(
            labelText: 'Plate number *',
            hintText: 'e.g. DXB A 12345',
            errorText: missing ? 'Needed for the invoice' : null,
          ),
          onChanged: (v) => s.setVehicle(no: v),
        ),
        if (s.vehicleTypes.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in s.vehicleTypes)
              ChoiceChip(label: Text(t), selected: s.cartVehicleType == t, onSelected: (on) => s.setVehicle(type: on ? t : '')),
          ]),
        ],
        if (s.washers.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Washer', style: TextStyle(fontSize: 13, color: AppColors.muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final w in s.washers)
              ChoiceChip(label: Text(w), selected: s.cartWasher == w, onSelected: (on) => s.setVehicle(washer: on ? w : '')),
          ]),
        ],
      ]),
    );
  }
}

/// Bottom sheet: the last washes of a plate.
Future<void> showVehicleHistory(BuildContext context, String plate) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * .7,
          child: _History(plate: plate),
        ),
      ),
    );

class _History extends StatelessWidget {
  final String plate;
  const _History({super.key, required this.plate});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: s.vehicleHistory(plate),
      builder: (context, snap) => ListView(padding: const EdgeInsets.all(16), children: [
        Text('Last washes · ${plate.toUpperCase()}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (snap.connectionState != ConnectionState.done) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
        if (snap.connectionState == ConnectionState.done && (snap.data ?? []).isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Text('First visit — no washes found for this plate.', style: TextStyle(color: AppColors.muted))),
        for (final r in snap.data ?? [])
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(
                    '${DateTime.tryParse('${r['posting_date']}') == null ? r['posting_date'] : DateFormat('EEE d MMM yyyy').format(DateTime.parse('${r['posting_date']}'))} · ${r['van_vehicle_no'] ?? ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(s.money((r['grand_total'] ?? 0) as num), style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
              Text((r['items'] as List? ?? []).join(', '), style: const TextStyle(fontSize: 13)),
              Text(
                [r['customer_name'] ?? r['customer'], r['van_vehicle_type'], if ((r['van_washer'] ?? '').toString().isNotEmpty) 'by ${r['van_washer']}', r['name']]
                    .where((x) => x != null && '$x'.isNotEmpty)
                    .join(' · '),
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// Home tile: find a vehicle by plate and see its history.
class FindVehicleScreen extends StatefulWidget {
  const FindVehicleScreen({super.key});
  @override
  State<FindVehicleScreen> createState() => _FindVehicleScreenState();
}

class _FindVehicleScreenState extends State<FindVehicleScreen> {
  final c = TextEditingController();
  String plate = '';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Find vehicle', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: c,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.2),
              decoration: InputDecoration(
                labelText: 'Plate number',
                suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: () => setState(() => plate = c.text.trim())),
              ),
              onSubmitted: (v) => setState(() => plate = v.trim()),
            ),
          ),
          if (plate.length >= 2) Expanded(child: _History(key: ValueKey(plate), plate: plate)),
        ]),
        bottomNavigationBar: plate.length >= 2
            ? BottomActions(children: [
                FilledButton.icon(
                  onPressed: () {
                    startWash(context);
                    context.read<AppState>().setVehicle(no: plate);
                  },
                  icon: const Icon(Icons.local_car_wash_outlined),
                  label: Text('New wash for ${plate.toUpperCase()}'),
                ),
              ])
            : null,
      );
}
