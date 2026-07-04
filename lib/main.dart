// main.dart v5.0 — AMOLED dark + orientación vertical fija
// Ubicación: lib/main.dart (punto de entrada, no se mueve)
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core/theme/app_theme.dart';
import 'presentation/screens/home/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]).then((_) => runApp(const HiFiApp()));
}

class HiFiApp extends StatelessWidget {
  const HiFiApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hi-Fi Bit-Perfect Player',
      debugShowCheckedModeBanner: false,
      theme: buildAmoledTheme(),
      home: const HomeScreen(),
    );
  }
}
