import 'dart:async';

import 'package:flutter/foundation.dart';

import '../logging/app_logger.dart';

/// Installs global error hooks. Errors are logged locally (redacted, debug
/// builds only). There is no crash reporting: the app sends nothing off-device.
void installErrorHandlers() {
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    AppLogger.error(
      'Flutter',
      'Uncaught framework error',
      details.exception,
      details.stack,
    );
    if (kDebugMode) previousOnError?.call(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    AppLogger.error('Platform', 'Uncaught async error', error, stack);
    return true;
  };
}

/// Runs [body] and logs anything that escapes it.
void runGuarded(FutureOr<void> Function() body) {
  runZonedGuarded(body, (error, stack) {
    AppLogger.error('Zone', 'Uncaught zone error', error, stack);
  });
}
