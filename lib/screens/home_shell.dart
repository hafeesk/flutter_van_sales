import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'home_screen.dart';
import 'location_screen.dart';
import '../services/tracker.dart';
import 'shift_screens.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  StreamSubscription? _net;
  Timer? _live, _full;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = context.read<AppState>();
    // live: small "what changed" call every 20 s while the app is on screen
    _live = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_foreground) s.liveSync();
    });
    // full refresh of everything every 10 minutes
    _full = Timer.periodic(const Duration(minutes: 10), (_) {
      if (_foreground) s.sync();
    });
    // signal back: push + pull right away
    _net = Connectivity().onConnectivityChanged.listen((r) {
      if (!r.contains(ConnectivityResult.none)) s.liveSync();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => s.sync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) context.read<AppState>().liveSync(); // catch up when the driver comes back to the app
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _net?.cancel();
    _live?.cancel();
    _full?.cancel();
    super.dispose();
  }

  bool _askedThisRun = false;

  /// GPS follows the shift: on while a shift is open, off otherwise.
  Future<void> _syncTracker(AppState s) async {
    if (!s.hasShift) {
      if (Tracker.running) await Tracker.stop();
      return;
    }
    if (Tracker.running) return;
    if (await Tracker.granted()) {
      await Tracker.start((p) => s.addGpsPoint(p.latitude, p.longitude, p.accuracy, p.speed));
      if (mounted) setState(() {});
    } else if (!Tracker.asked && !_askedThisRun && mounted) {
      _askedThisRun = true;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const LocationScreen()));
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncTracker(s));
    if (!s.hasShift) return const OpenShiftScreen();
    return const HomeScreen();
  }
}
