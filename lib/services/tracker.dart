import 'dart:async';
import 'dart:io';

import 'package:geolocator/geolocator.dart';

import '../data/local_store.dart';

/// GPS during an open shift only. On Android a foreground service keeps the
/// route recording while the app is in the background (with a notification),
/// and stops when the shift closes. A point every ~2 minutes / 50 m.
class Tracker {
  static StreamSubscription<Position>? _sub;
  static Position? last;
  static void Function(Position p)? _onPoint;

  static bool get running => _sub != null;
  static bool get asked => LocalStore.settings.get('gpsAsked', defaultValue: false) as bool;
  static Future<void> markAsked() => LocalStore.settings.put('gpsAsked', true);

  static Future<bool> granted() async {
    final p = await Geolocator.checkPermission();
    return p == LocationPermission.whileInUse || p == LocationPermission.always;
  }

  /// Shows Android's permission prompt. Returns true when allowed.
  static Future<bool> request() async {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
      return false;
    }
    if (!await Geolocator.isLocationServiceEnabled()) await Geolocator.openLocationSettings();
    return p == LocationPermission.whileInUse || p == LocationPermission.always;
  }

  static Future<void> start(void Function(Position p) onPoint) async {
    _onPoint = onPoint;
    if (_sub != null || !await granted()) return;
    final LocationSettings settings = Platform.isAndroid
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 50,
            intervalDuration: const Duration(minutes: 2),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Van Sales',
              notificationText: 'Recording your route during the shift',
              setOngoing: true,
              enableWakeLock: false,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 50);
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
      (p) {
        last = p;
        _onPoint?.call(p);
      },
      onError: (_) {}, // GPS off / no fix: keep the shift going without points
    );
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  /// Best current location for a visit: a recent fix, else a quick new one.
  static Future<Position?> here() async {
    try {
      if (last != null && DateTime.now().difference(last!.timestamp).inSeconds < 120) return last;
      if (!await granted()) return null;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 6)),
      );
      last = p;
      return p;
    } catch (_) {
      return last;
    }
  }
}
