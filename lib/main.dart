import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await StorageService.loadSettings();
  final initialDark = settings['dark'] == true;
  runApp(EasyRentApp(initialDark: initialDark));
}

class EasyRentApp extends StatefulWidget {
  final bool initialDark;
  const EasyRentApp({super.key, required this.initialDark});

  @override
  State<EasyRentApp> createState() => _EasyRentAppState();
}

class _EasyRentAppState extends State<EasyRentApp> {
  late bool _isDark;

  @override
  void initState() {
    super.initState();
    _isDark = widget.initialDark;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EasyRent Tracker',
      debugShowCheckedModeBanner: false,
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF2563EB),
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF2563EB),
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      home: PropertyHome(
        onThemeChanged: (isDark) => setState(() => _isDark = isDark),
      ),
    );
  }
}
