import 'package:hive_flutter/hive_flutter.dart';

/// Thin wrapper over Hive. Everything is stored as plain JSON-like maps,
/// so no type adapters / code generation are needed.
class LocalStore {
  static late Box settings; // connection + POS profile choice
  static late Box master; // customers, items, prices, stock, profile…
  static late Box docs; // local invoices / payments keyed by localId
  static late Box queue; // pending pushes to ERPNext, in insertion order
  static late Box gps; // route points recorded during shifts
  static late Box parked; // unsent items kept after sign-out, per user

  static Future<void> init() async {
    await Hive.initFlutter();
    settings = await Hive.openBox('settings');
    master = await Hive.openBox('master');
    docs = await Hive.openBox('docs');
    queue = await Hive.openBox('queue');
    gps = await Hive.openBox('gps');
    parked = await Hive.openBox('parked');
  }

  /// Deep-converts Hive's Map<dynamic,dynamic> into Map<String,dynamic>.
  static Map<String, dynamic> map(dynamic v) =>
      v == null ? <String, dynamic>{} : Map<String, dynamic>.from((v as Map).map((k, val) => MapEntry(k.toString(), _norm(val))));

  static List<Map<String, dynamic>> list(dynamic v) =>
      v == null ? <Map<String, dynamic>>[] : (v as List).map((e) => map(e)).toList();

  static dynamic _norm(dynamic v) {
    if (v is Map) return map(v);
    if (v is List) return v.map(_norm).toList();
    return v;
  }
}
