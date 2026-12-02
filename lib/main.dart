import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'data/local_store.dart';
import 'state/app_state.dart';
import 'screens/setup_screen.dart';
import 'screens/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalStore.init();
  final state = AppState();
  await state.load();
  runApp(ChangeNotifierProvider.value(value: state, child: const VanSalesApp()));
}

class AppColors {
  static const ink = Color(0xFF111827);
  static const muted = Color(0xFF4B5563);
  static const bg = Color(0xFFF4F5F7);
  static const line = Color(0xFFE5E7EB);
  static const accent = Color(0xFF2563EB);
  static const good = Color(0xFF065F46);
  static const goodBg = Color(0xFFD1FAE5);
  static const warn = Color(0xFF9A3412);
  static const warnBg = Color(0xFFFFEDD5);
}

class VanSalesApp extends StatelessWidget {
  const VanSalesApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: AppColors.accent, primary: AppColors.accent),
      scaffoldBackgroundColor: AppColors.bg,
    );
    return MaterialApp(
      title: 'Van Sales',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: AppColors.ink),
        appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: AppColors.ink, elevation: 0),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: AppColors.ink, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        ),
        cardTheme: CardThemeData(color: Colors.white, elevation: 0, margin: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      ),
      home: Consumer<AppState>(
        builder: (_, s, __) => s.isConfigured ? const HomeShell() : const SetupScreen(),
      ),
    );
  }
}
