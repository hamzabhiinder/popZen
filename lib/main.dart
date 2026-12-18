import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'services/ads_service.dart';
import 'services/sound_service.dart';
import 'services/stats_service.dart';
import 'services/unlock_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await UnlockService.instance.init();
  await StatsService.instance.init();
  SoundService.instance.init();
  // Don't block app start on ads.
  AdsService.instance.init();
  runApp(const PopZenApp());
}

class PopZenApp extends StatelessWidget {
  const PopZenApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PopZen',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF7C4DFF),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF12101C),
      ),
      home: const HomeScreen(),
    );
  }
}
