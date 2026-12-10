import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:firefly/CustomUI/NoticeOverlay.dart';
import 'package:firefly/Model/models.dart';
import 'package:firefly/Screens/callscreen.dart';
import 'package:firefly/Screens/homescreen.dart';
import 'package:firefly/Screens/welcomescreen.dart';
import 'package:firefly/data/app_settings.dart';
import 'package:firefly/data/providers.dart';
import 'Services/SettingsService.dart';
import 'theme.dart';

final GlobalKey<NavigatorState> appNavigatorKey =
GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  await settings.init();

  final container = ProviderContainer();
  final db = container.read(dbProvider);

  // zapisz nazwę urządzenia tylko wtedy, gdy jeszcze jej nie ma
  if (await db.getPref('deviceName') == null) {
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      await db.setPref('deviceName', '${info.manufacturer} ${info.model}');
    } catch (_) {}
  }

  // przywroc zapamietany motyw (System / Light / Dark)
  final prefs = <String, String>{
    'themeMode': await db.getPref('themeMode') ?? 'system',
  };

  container.read(themeNotifierProvider.notifier).setTheme(
    AppSettings.from(prefs).themeMode,
  );


  // automatyczne czyszczenie starych plików (nie blokuje startu)
  container.read(storageProvider).purgeExpired().catchError((_) => 0);

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const MyApp(),
    ),
  );
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Messenger wie, czy aplikacja jest na pierwszym planie (potwierdzenia odczytu, banery)
    _lifecycle = AppLifecycleListener(
      onStateChange: (s) => ref
          .read(messengerProvider.notifier)
          .setForeground(s == AppLifecycleState.resumed),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Uruchom Messengera od razu, zeby lacza i wykrywanie dzialaly od startu
      ref.read(messengerProvider);
      requestPermissions();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> requestPermissions() async {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkVersion = androidInfo.version.sdkInt;

    if (sdkVersion >= 33) {
      final status = await Permission.nearbyWifiDevices.request();
      debugPrint('Nearby WiFi: $status');
    } else {
      final status = await Permission.locationWhenInUse.request();
      debugPrint('Location: $status');
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeNotifierProvider);
    final textScale = ref.watch(settingsProvider.select((s) => s.textScale));

    // przychodzace polaczenie otwiera ekran rozmowy
    ref.listen<CallPhase>(messengerProvider.select((m) => m.call.phase), (prev, next) {
      if (next == CallPhase.incoming) {
        appNavigatorKey.currentState?.push(
          MaterialPageRoute(builder: (_) => const CallScreen()),
        );
      }
    });

    return MaterialApp(
      navigatorKey: appNavigatorKey,
      debugShowCheckedModeBanner: false,
      title: "Firefly",
      theme: FlylorsTheme.light,
      darkTheme: FlylorsTheme.dark,
      themeMode: themeMode,
      themeAnimationDuration: const Duration(milliseconds: 25),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
          child: Stack(
            children: [
              if (child != null) child,
              const NoticeOverlay(),
            ],
          ),
        );
      },
      home: const _Root(),
    );
  }
}

/// Pierwsze uruchomienie -> ekran powitalny, potem ekran glowny.
class _Root extends ConsumerWidget {
  const _Root();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    if (!s.loaded) return const Scaffold(body: SizedBox.expand());
    if (!s.onboarded) return const Welcomescreen();
    return const SafeArea(child: Homescreen());
  }
}