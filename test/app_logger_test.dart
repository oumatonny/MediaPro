import 'package:flutter_test/flutter_test.dart';
import 'package:mediapro/core/logging/app_logger.dart';

void main() {
  group('AppLogger.redact', () {
    test('removes filesystem paths', () {
      expect(
        AppLogger.redact('failed to open /storage/emulated/0/DCIM/secret.mp4'),
        'failed to open <redacted-path>',
      );
    });

    test('removes content and file URIs', () {
      expect(
        AppLogger.redact(
          'uri content://com.android.providers/document/123 and '
          'file:///sdcard/x.mp3',
        ),
        'uri <redacted-path> and <redacted-path>',
      );
    });

    test('leaves ordinary messages untouched', () {
      expect(
        AppLogger.redact('scan finished in 12 ms'),
        'scan finished in 12 ms',
      );
    });
  });
}
