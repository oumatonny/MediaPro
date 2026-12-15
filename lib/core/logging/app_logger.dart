import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Minimal privacy-preserving logger.
///
/// Rules (see todo.md, Phase 1 and Phase 7):
/// * Never pass file contents, vault data, PINs or keys to this logger.
/// * Messages are scrubbed of file paths and content URIs before output, so an
///   accidental interpolation of a path does not leak a user's file names.
/// * Nothing is written in release builds and nothing leaves the device.
abstract final class AppLogger {
  static final _pathPattern = RegExp(
    r'(content|file)://\S+|(/storage|/sdcard|/data)/\S+',
    caseSensitive: false,
  );

  /// Replaces file-system paths and content/file URIs with a placeholder.
  @visibleForTesting
  static String redact(String message) =>
      message.replaceAll(_pathPattern, '<redacted-path>');

  static void debug(String tag, String message) => _log(tag, message, 500);

  static void info(String tag, String message) => _log(tag, message, 800);

  static void warning(String tag, String message) => _log(tag, message, 900);

  /// Logs an error. Only the error's runtime type and a redacted message are
  /// recorded; stack traces are kept in debug builds for diagnosis.
  static void error(
    String tag,
    String message, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    final detail = error == null
        ? ''
        : ' (${error.runtimeType}: ${redact(error.toString())})';
    _log(tag, '$message$detail', 1000, stackTrace);
  }

  static void _log(
    String tag,
    String message,
    int level, [
    StackTrace? stackTrace,
  ]) {
    if (kReleaseMode) return;
    developer.log(
      redact(message),
      name: 'MediaPro.$tag',
      level: level,
      stackTrace: stackTrace,
    );
  }
}
