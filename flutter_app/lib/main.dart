import 'package:device_preview/device_preview.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'config/app_config.dart';
import 'screens/connection_screen.dart';
import 'screens/display_settings_screen.dart';
import 'screens/haptic_settings_screen.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'services/api_service.dart';
import 'services/database_service.dart';
import 'services/feedback_service.dart';
import 'services/socket_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final appConfig = AppConfig();
  await appConfig.loadSettings();

  final apiService = ApiService(appConfig);
  final socketService = SocketService(appConfig);
  final feedbackService = FeedbackService(appConfig);
  final databaseService = DatabaseService();

  runApp(
    DevicePreview(
      enabled: !kReleaseMode,
      builder: (_) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: appConfig),
          Provider.value(value: apiService),
          ChangeNotifierProvider.value(value: socketService),
          Provider.value(value: feedbackService),
          Provider.value(value: databaseService),
        ],
        child: const SoundBridgeApp(),
      ),
    ),
  );
}

class SoundBridgeApp extends StatelessWidget {
  const SoundBridgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfig>();

    return MaterialApp(
      title: 'SoundBridge AI',
      debugShowCheckedModeBanner: false,
      locale: DevicePreview.locale(context),
      builder: DevicePreview.appBuilder,
      themeMode: config.isDarkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.blue,
        brightness: Brightness.light,
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.blue,
        brightness: Brightness.dark,
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      initialRoute: '/',
      routes: {
        '/': (_) => const HomeScreen(),
        '/settings': (_) => const SettingsScreen(),
        '/connection': (_) => const ConnectionScreen(),
        '/history': (_) => const HistoryScreen(),
        '/display-settings': (_) => const DisplaySettingsScreen(),
        '/haptic-settings': (_) => const HapticSettingsScreen(),
      },
    );
  }
}
