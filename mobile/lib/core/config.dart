import 'package:flutter/foundation.dart';

/// Where the Nimbu API lives. Override at build time:
///   flutter run --dart-define=API_BASE_URL=https://nimbu-api.onrender.com
/// Defaults: the Android emulator reaches the host PC at 10.0.2.2; everything else uses localhost.
class AppConfig {
  static const _fromEnv = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    if (_fromEnv.isNotEmpty) return _fromEnv.replaceAll(RegExp(r'/+$'), '');
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
      return 'http://10.0.2.2:5116';
    return 'http://localhost:5116';
  }
}
