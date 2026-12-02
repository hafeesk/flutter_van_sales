import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'collect_screen.dart';
import 'invoice_screen.dart';
import 'shift_screens.dart';
import 'stock_screen.dart';
import 'today_screen.dart';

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
    return Scaffold(
      body: IndexedStack(
        index: s.tab,
        children: const [TodayScreen(), InvoiceScreen(), StockScreen(), CollectScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: s.tab,
        onDestinationSelected: s.setTab,
        backgroundColor: Colors.white,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.route_outlined), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Sell'),
          NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Stock'),
          NavigationDestination(icon: Icon(Icons.payments_outlined), label: 'Collect'),
        ],
      ),
    );
  }
}
