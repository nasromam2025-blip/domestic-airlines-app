import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/home_webview_screen.dart';
import 'services/notification_service.dart';

/// Official brand colors extracted from fly.domesticairlines.dz stylesheet.
abstract final class BrandColors {
  static const Color navy = Color(0xFF1A2847);
  static const Color green = Color(0xFF4C9D2B);
  static const Color red = Color(0xFFE31D1B);
  static const Color slate = Color(0xFF667085);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.initialize();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(const DomesticAirlinesApp());
}

class DomesticAirlinesApp extends StatelessWidget {
  const DomesticAirlinesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'الخطوط الجوية الداخلية',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: BrandColors.navy,
          primary: BrandColors.navy,
          secondary: BrandColors.green,
          tertiary: BrandColors.red,
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: BrandColors.green,
          secondary: BrandColors.green,
          tertiary: BrandColors.red,
          brightness: Brightness.dark,
        ),
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const HomeWebViewScreen(),
    );
  }
}
