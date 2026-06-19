// main.dart v4.0 — AMOLED dark + orientación vertical fija
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_theme.dart';
import 'home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      navigationBarColor: Colors.black,
      navigationBarIconBrightness: Brightness.light,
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
