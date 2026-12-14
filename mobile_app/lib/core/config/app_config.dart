class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080/api/v1',
  );

  static const String wsUrl = String.fromEnvironment(
    'API_WS_URL',
    defaultValue: '',
  );

  /// Demo mode keeps the end-to-end flow usable without a bundled ML model.
  /// Set --dart-define=DEMO_DETECTION_MODE=false when a real model is wired.
  static const bool demoDetectionMode = bool.fromEnvironment(
    'DEMO_DETECTION_MODE',
    defaultValue: true,
  );
}
