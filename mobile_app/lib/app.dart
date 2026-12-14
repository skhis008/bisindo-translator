import 'package:flutter/material.dart';

import 'features/translation/screens/translator_screen.dart';

class BisindoApp extends StatefulWidget {
  const BisindoApp({super.key});

  @override
  State<BisindoApp> createState() => _BisindoAppState();
}

class _BisindoAppState extends State<BisindoApp> {
  ThemeMode _mode = ThemeMode.dark;
  double _textScale = 1.0;
  bool _highContrast = false;

  void _updateSettings({ThemeMode? mode, double? textScale, bool? highContrast}) {
    setState(() {
      _mode = mode ?? _mode;
      _textScale = textScale ?? _textScale;
      _highContrast = highContrast ?? _highContrast;
    });
  }

  @override
  Widget build(BuildContext context) {
    final baseDark = ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB), brightness: Brightness.dark);
    final baseLight = ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB), brightness: Brightness.light);
    final dark = _highContrast
        ? baseDark.copyWith(
            surface: const Color(0xFF0A0A0A),
            primary: const Color(0xFF60A5FA),
            onSurface: Colors.white,
            secondaryContainer: const Color(0xFF1E3A5F),
          )
        : baseDark;
    final light = _highContrast
        ? baseLight.copyWith(
            surface: Colors.white,
            primary: const Color(0xFF0B3DA8),
            onSurface: Colors.black,
            secondaryContainer: const Color(0xFFDCEBFF),
          )
        : baseLight;

    return MaterialApp(
      title: 'BISINDO Translator',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: ThemeData(useMaterial3: true, colorScheme: light),
      darkTheme: ThemeData(useMaterial3: true, colorScheme: dark),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(_textScale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: TranslatorScreen(
        settings: AccessibilitySettings(mode: _mode, textScale: _textScale, highContrast: _highContrast),
        onSettingsChanged: _updateSettings,
      ),
    );
  }
}

class AccessibilitySettings {
  final ThemeMode mode;
  final double textScale;
  final bool highContrast;
  const AccessibilitySettings({required this.mode, required this.textScale, required this.highContrast});
}
