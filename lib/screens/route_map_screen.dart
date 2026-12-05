import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../main.dart';
import '../services/tracker.dart';
import '../state/app_state.dart';
import 'location_screen.dart';

/// Today's route on a map, numbered visits, km driven and a visit timeline.
class RouteMapScreen extends StatelessWidget {
  const RouteMapScreen({super.key});

  static Color _visitColor(String? outcome) => switch (outcome) {
        'No sale' => const Color(0xFFF59E0B),
        'Payment' => const Color(0xFF0E7490),
        _ => const Color(0xFF10B981),
      };

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final points = s.todayPoints;
    final track = points.map((p) => LatLng((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble())).toList();
    final visits = s.todayVisits;
    final placed = visits.where((v) => v['lat'] != null && v['lng'] != null).toList();
    final here = Tracker.last == null ? (track.isEmpty ? null : track.last) : LatLng(Tracker.last!.latitude, Tracker.last!.longitude);
    final all = [...track, ...placed.map((v) => LatLng((v['lat'] as num).toDouble(), (v['lng'] as num).toDouble())), if (here != null) here];

    var meters = 0.0;
    for (var i = 1; i < track.length; i++) {
      meters += Geolocator.distanceBetween(track[i - 1].latitude, track[i - 1].longitude, track[i].latitude, track[i].longitude);
    }
    final start = DateTime.tryParse((s.shift?['start'] ?? (points.isEmpty ? '' : points.first['t'])).toString());
    final onRoad = start == null ? Duration.zero : DateTime.now().difference(start);
    final lastPoint = points.isEmpty ? null : DateTime.tryParse(points.last['t'].toString());

    return Scaffold(
      body: Stack(children: [
        Positioned.fill(
          bottom: MediaQuery.of(context).size.height * 0.45 - 20,
          child: all.isEmpty
              ? Container(
                  color: const Color(0xFFEAF0EC),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(32),
                  child: const Text('No location recorded yet today.\nIt appears once you start driving with location on.', textAlign: TextAlign.center),
                )
              : FlutterMap(
                  options: MapOptions(
                    initialCenter: all.last,
                    initialZoom: 14,
                    initialCameraFit: all.length > 1 ? CameraFit.bounds(bounds: LatLngBounds.fromPoints(all), padding: const EdgeInsets.all(48)) : null,
                  ),
                  children: [
                    TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.vkr.van_sales'),
                    if (track.length > 1) PolylineLayer(polylines: [Polyline(points: track, strokeWidth: 5, color: AppColors.accent)]),
                    MarkerLayer(markers: [
                      ...placed.asMap().entries.map((e) => Marker(
                            point: LatLng((e.value['lat'] as num).toDouble(), (e.value['lng'] as num).toDouble()),
                            width: 34,
                            height: 34,
                            child: Container(
                              decoration: BoxDecoration(
                                color: _visitColor(e.value['outcome']),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 3),
                                boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4)],
                              ),
                              alignment: Alignment.center,
                              child: Text('${e.key + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                            ),
                          )),
                      if (here != null)
                        Marker(
                          point: here,
                          width: 40,
                          height: 40,
                          child: Container(
                            decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: 0.2), shape: BoxShape.circle),
                            alignment: Alignment.center,
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                            ),
                          ),
                        ),
                    ]),
                    const RichAttributionWidget(attributions: [TextSourceAttribution('OpenStreetMap contributors')]),
                  ],
                ),
        ),
        // back + live chip
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                elevation: 2,
                child: IconButton(tooltip: 'Back', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back)),
              ),
              const Spacer(),
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
                elevation: 2,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: Tracker.running ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LocationScreen())),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.location_on, size: 16, color: Tracker.running ? AppColors.accent : AppColors.warn),
                      const SizedBox(width: 4),
                      Text(
                        Tracker.running
                            ? 'Live${lastPoint == null ? '' : ' · ${DateTime.now().difference(lastPoint).inMinutes} min ago'}'
                            : 'Tracking off · turn on',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Tracker.running ? const Color(0xFF1D4ED8) : AppColors.warn),
                      ),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ),
        // bottom sheet
        DraggableScrollableSheet(
          initialChildSize: 0.45,
          minChildSize: 0.2,
          maxChildSize: 0.9,
          builder: (_, scroll) => Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              boxShadow: [BoxShadow(color: Color(0x140F172A), blurRadius: 20, offset: Offset(0, -6))],
            ),
            child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 10, 16, 24), children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 12),
              const Text('My route today', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: _stat('${(meters / 1000).toStringAsFixed(meters < 10000 ? 1 : 0)} km', 'driven')),
                const SizedBox(width: 8),
                Expanded(child: _stat('${onRoad.inHours}h ${onRoad.inMinutes % 60}m', 'on the road')),
                const SizedBox(width: 8),
                Expanded(child: _stat('${s.visitedCount} / ${s.customers.length}', 'shops')),
              ]),
              const SizedBox(height: 16),
              if (start != null) _event(DateFormat('HH:mm').format(start), 'Shift opened', s.warehouse, AppColors.ink),
              ...visits.asMap().entries.map((e) {
                final v = e.value;
                final t = DateTime.tryParse((v['visited_at'] ?? '').toString());
                final what = switch (v['outcome']) {
                  'No sale' => 'No sale · ${v['reason'] ?? ''}',
                  'Payment' => 'Payment ${s.money((v['amount'] ?? 0) as num)} collected',
                  _ => 'Sale ${s.money((v['amount'] ?? 0) as num)}',
                };
                return _event(t == null ? '' : DateFormat('HH:mm').format(t), '${e.key + 1}. ${s.customerName(v['customer'])}',
                    '$what${v['lat'] == null ? ' · no GPS' : ''}', _visitColor(v['outcome']));
              }),
              if (s.nextStop != null) _event('now', 'Next: ${s.nextStop!['customer_name'] ?? s.nextStop!['name']}', 'On the way', AppColors.accent, last: true),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _stat(String v, String l) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(child: Text(v, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          Text(l, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      );

  Widget _event(String time, String title, String sub, Color dot, {bool last = false}) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 20,
            child: Column(children: [
              Container(
                width: 16,
                height: 16,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: AppColors.line, spreadRadius: 1)]),
              ),
              if (!last) Expanded(child: Container(width: 2, color: const Color(0xFFE2E8F0))),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                Text(sub, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ),
          Text(time, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
        ]),
      );
}
