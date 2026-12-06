import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'shared.dart';

class AppTheme {
  static final mode = ValueNotifier<ThemeMode>(ThemeMode.system);
  static String get name => mode.value.name;
  static Future<void> setAccountMode(ApiClient api, String name) async {
    await setMode(name);
    try {
      final current =
          await api.request('GET', '/preferences') as Map<String, dynamic>;
      await api.request('PUT', '/preferences',
          body: {...current, 'theme_mode': name});
    } catch (_) {/* Local appearance remains available while offline. */}
  }

  static Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    mode.value = ThemeMode.values.firstWhere(
        (v) => v.name == prefs.getString('appearance'),
        orElse: () => ThemeMode.system);
  }

  static Future<void> setMode(String name) async {
    mode.value = ThemeMode.values
        .firstWhere((v) => v.name == name, orElse: () => ThemeMode.system);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('appearance', mode.value.name);
  }

  static ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final surface = dark ? const Color(0xff121e32) : Colors.white;
    final ink = dark ? const Color(0xffedf2fc) : const Color(0xff172941);
    final line = dark ? const Color(0xff27354c) : const Color(0xffe4eaf2);
    final scheme = ColorScheme.fromSeed(
            seedColor: const Color(0xff476bfa), brightness: brightness)
        .copyWith(
      primary: dark ? const Color(0xff9caeff) : const Color(0xff476bfa),
      surface: surface,
      onSurface: ink,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Segoe UI',
      scaffoldBackgroundColor:
          dark ? const Color(0xff0b1323) : const Color(0xfff3f6fc),
      dividerColor: line,
      textTheme: TextTheme(
        headlineMedium: TextStyle(
            color: ink, fontWeight: FontWeight.w800, letterSpacing: -1.2),
        headlineSmall: TextStyle(
            color: ink, fontWeight: FontWeight.w800, letterSpacing: -.7),
        titleLarge: TextStyle(
            color: ink, fontWeight: FontWeight.w800, letterSpacing: -.5),
        titleMedium: TextStyle(color: ink, fontWeight: FontWeight.w700),
        bodyMedium: TextStyle(color: ink, height: 1.45),
      ),
      cardTheme: CardThemeData(
          color: surface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: line))),
      inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: dark ? const Color(0xff18253c) : const Color(0xfff6f8fc),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: line)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: line)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 15, vertical: 16)),
      appBarTheme: AppBarTheme(
          backgroundColor: surface,
          foregroundColor: ink,
          surfaceTintColor: Colors.transparent),
      navigationBarTheme: NavigationBarThemeData(
          backgroundColor: surface,
          indicatorColor: scheme.primary.withValues(alpha: .13)),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              backgroundColor: const Color(0xff476bfa),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              foregroundColor: ink,
              side: BorderSide(color: line),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)))),
    );
  }
}

class WorkspaceApp extends StatefulWidget {
  const WorkspaceApp({super.key, required this.home});
  final Widget home;
  @override
  State<WorkspaceApp> createState() => _WorkspaceAppState();
}

class _WorkspaceAppState extends State<WorkspaceApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.mode,
      builder: (context, mode, _) {
        AppPalette.dark = mode == ThemeMode.dark ||
            (mode == ThemeMode.system &&
                WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                    Brightness.dark);
        return MaterialApp(
            title: 'GigOS',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.theme(Brightness.light),
            darkTheme: AppTheme.theme(Brightness.dark),
            themeMode: mode,
            home: widget.home);
      });
}
