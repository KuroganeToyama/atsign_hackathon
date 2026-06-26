import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/atsign_gate_screen.dart';
import 'screens/welcome_auth_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final hasAtsign = (prefs.getString('stored_atsign') ?? '').isNotEmpty;
  runApp(IntelPipelineApp(skipGate: hasAtsign));
}

class IntelPipelineApp extends StatelessWidget {
  final bool skipGate;
  const IntelPipelineApp({super.key, required this.skipGate});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Intel Pipeline',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1A237E),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        cardTheme: const CardThemeData(elevation: 2),
      ),
      home: skipGate ? const WelcomeAuthScreen() : const AtsignGateScreen(),
    );
  }
}
