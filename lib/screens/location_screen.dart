import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../services/tracker.dart';
import '../state/app_state.dart';

/// Explains GPS before Android's permission prompt.
class LocationScreen extends StatefulWidget {
  const LocationScreen({super.key});
  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  bool _busy = false;

  Future<void> _allow() async {
    setState(() => _busy = true);
    final s = context.read<AppState>();
    await Tracker.markAsked();
    final ok = await Tracker.request();
    if (ok) await Tracker.start((p) => s.addGpsPoint(p.latitude, p.longitude, p.accuracy, p.speed));
    if (mounted) Navigator.pop(context, ok);
  }

  Widget _why(IconData icon, String title, String sub) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: const Color(0xFFDBEAFE), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: const Color(0xFF1D4ED8)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Text(sub, style: const TextStyle(fontSize: 14, color: AppColors.muted, height: 1.4)),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 32, 24, 16), children: [
            Center(
              child: Container(
                width: 96,
                height: 96,
                decoration: const BoxDecoration(color: Color(0xFFDBEAFE), shape: BoxShape.circle),
                child: const Icon(Icons.location_on, size: 52, color: AppColors.accent),
              ),
            ),
            const SizedBox(height: 20),
            const Text('Turn on location for your shift', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text('So your route and visits are recorded without typing anything.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: AppColors.muted)),
            const SizedBox(height: 24),
            _why(Icons.schedule, 'Only while your shift is open', 'Starts when you open a shift and stops when you close it. Android shows a small notification while it runs.'),
            _why(Icons.shopping_cart_outlined, 'Saves where each visit happens', 'Every sale, payment and no-sale visit gets its location.'),
            _why(Icons.map_outlined, 'Shows your route on a map', 'See where you went today and how far you drove.'),
            _why(Icons.battery_charging_full, 'Light on battery', 'A point every couple of minutes while driving, not all the time.'),
          ]),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              FilledButton(onPressed: _busy ? null : _allow, child: const Text('Allow location')),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () async {
                  await Tracker.markAsked();
                  if (context.mounted) Navigator.pop(context, false);
                },
                child: const Text('Not now', style: TextStyle(fontSize: 15, color: AppColors.muted)),
              ),
            ]),
          ),
        ),
      );
}
