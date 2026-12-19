import 'package:flutter/material.dart';

import 'data/quran_repository.dart';
import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';
import 'services/prefs.dart';
import 'theme/app_theme.dart';

const String appName = 'ترسيخ';

class TarseekhApp extends StatefulWidget {
  const TarseekhApp({super.key});

  @override
  State<TarseekhApp> createState() => _TarseekhAppState();
}

class _TarseekhAppState extends State<TarseekhApp> {
  bool _dark = AppPrefs.dark;
  bool _showSplash = true;

  Future<void> _toggleTheme() async {
    final value = !_dark;
    await AppPrefs.setDark(value);
    if (!mounted) return;
    setState(() => _dark = value);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 650),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: _showSplash
            ? SplashScreen(
                key: const ValueKey('splash'),
                onFinished: () => setState(() => _showSplash = false),
              )
            : HomeScreen(
                key: const ValueKey('home'),
                repository: QuranRepository.instance,
                dark: _dark,
                onThemeToggle: _toggleTheme,
              ),
      ),
    );
  }
}
