import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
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
    return MaterialApp(
      title: 'BISINDO Translator',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: AppTheme.light(highContrast: _highContrast),
      darkTheme: AppTheme.dark(highContrast: _highContrast),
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
