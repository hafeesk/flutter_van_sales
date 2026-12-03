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

class _HomeShellState extends State<HomeShell> {
  StreamSubscription? _net;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    // push the queue whenever the network comes back, and every 5 minutes
    _net = Connectivity().onConnectivityChanged.listen((r) {
      if (!r.contains(ConnectivityResult.none)) s.sync();
    });
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => s.sync());
    WidgetsBinding.instance.addPostFrameCallback((_) => s.sync());
  }

  @override
  void dispose() {
    _net?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.hasShift) return const OpenShiftScreen();
    return const HomeScreen();
  }
}
