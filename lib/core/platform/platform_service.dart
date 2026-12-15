import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logging/app_logger.dart';

/// One mounted storage volume.
class StorageVolume {
  const StorageVolume({
    required this.name,
    required this.primary,
    required this.removable,
    this.total,
    this.free,
  });

  final String name;
  final bool primary;
  final bool removable;

  /// Null when Android does not report reliable figures for this volume.
  final int? total;
  final int? free;
}

/// Small Android integrations that need no plugin: screen, volume,
/// picture-in-picture, sharing, storage figures.
class PlatformService {
  PlatformService() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'pipChanged') {
        _pip.add(call.arguments == true);
      }
    });
  }

  static const _channel = MethodChannel('mediapro/platform');
  final _pip = StreamController<bool>.broadcast();

  /// True while the app is shown as a picture-in-picture window.
  Stream<bool> get pictureInPicture => _pip.stream;

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null; // tests and non-Android hosts
    } on PlatformException catch (e) {
      AppLogger.warning('Platform', '$method failed: ${e.code}');
      return null;
    }
  }

  Future<void> keepScreenOn(bool on) => _call<void>('keepScreenOn', {'on': on});

  Future<({String name, int code})?> appVersion() async {
    final m = await _call<Map<Object?, Object?>>('appVersion');
    if (m == null) return null;
    return (name: (m['name'] as String?) ?? '', code: (m['code'] as int?) ?? 0);
  }

  Future<double> brightness() async =>
      await _call<double>('getBrightness') ?? 0.5;

  /// Window brightness 0-1, or -1 to return to the system setting.
  Future<void> setBrightness(double value) =>
      _call<void>('setBrightness', {'value': value});

  Future<({int current, int max})> volume() async {
    final m = await _call<Map<Object?, Object?>>('getVolume');
    return (
      current: (m?['current'] as int?) ?? 0,
      max: (m?['max'] as int?) ?? 15,
    );
  }

  Future<void> setVolume(int value) =>
      _call<void>('setVolume', {'value': value});

  Future<bool> pipSupported() async =>
      await _call<bool>('pipSupported') ?? false;

  Future<bool> enterPip(int width, int height) async =>
      await _call<bool>('enterPip', {'width': width, 'height': height}) ??
      false;

  Future<bool> share(List<String> uris, String mime) async =>
      await _call<bool>('share', {'uris': uris, 'mime': mime}) ?? false;

  /// Opens a file in another app. False when no app can open it.
  Future<bool> openWith(String uri, String mime) async =>
      await _call<bool>('openWith', {'uri': uri, 'mime': mime}) ?? false;

  Future<List<StorageVolume>> storage() async {
    final list = await _call<List<Object?>>('storage') ?? const [];
    return [
      for (final v in list.whereType<Map<Object?, Object?>>())
        StorageVolume(
          name: (v['name'] as String?) ?? 'Storage',
          primary: v['primary'] == true,
          removable: v['removable'] == true,
          total: v['total'] as int?,
          free: v['free'] as int?,
        ),
    ];
  }

  Future<int> cacheSize() async => await _call<int>('cacheSize') ?? 0;

  Future<void> clearCache() => _call<void>('clearCache');
}

final platformServiceProvider = Provider<PlatformService>(
  (ref) => PlatformService(),
);
