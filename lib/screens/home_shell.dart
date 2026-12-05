import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'home_screen.dart';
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

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.hasShift) return const OpenShiftScreen();
    return const HomeScreen();
  }
}
