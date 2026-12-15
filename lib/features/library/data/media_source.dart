import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/media_item.dart';

/// Reads the device media index. Abstract so tests can supply fixed data.
abstract class MediaSource {
  /// Lists one kind of media. [scanId] lets [cancelScan] stop it.
  Future<List<MediaItem>> query(MediaKind kind, {String? scanId});

  Future<void> cancelScan(String scanId) async {}

  /// False when the file was deleted or moved since the last scan.
  Future<bool> exists(MediaItem item) async => true;

  /// Asks Android to delete library items (system confirmation dialog,
  /// Android 11+). Returns true when the user confirmed.
  Future<bool> delete(List<MediaItem> items) async => false;

  /// Content fingerprint (size + first/last MB) for duplicate detection.
  Future<String?> fingerprint(MediaItem item) async => null;

  /// JPEG preview about [size] px, or null when there is none.
  Future<Uint8List?> thumbnail(MediaItem item, int size);

  /// Full photo scaled to at most [maxSide] px, or null if unreadable.
  Future<Uint8List?> image(MediaItem item, int maxSide);
}

class MediaStoreSource implements MediaSource {
  static const _channel = MethodChannel('mediapro/media');

  @override
  Future<List<MediaItem>> query(MediaKind kind, {String? scanId}) async {
    final rows = await _channel.invokeListMethod<Object?>('query', {
      'kind': kind.name,
      'scanId': ?scanId,
    });
    return [
      for (final row in rows ?? const <Object?>[])
        if (row is Map) MediaItem.fromMap(kind, row),
    ];
  }

  @override
  Future<void> cancelScan(String scanId) =>
      _channel.invokeMethod<void>('cancelScan', {'scanId': scanId});

  @override
  Future<bool> exists(MediaItem item) async {
    try {
      return await _channel.invokeMethod<bool>('exists', {'uri': item.uri}) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> delete(List<MediaItem> items) async {
    try {
      return await _channel.invokeMethod<bool>('delete', {
            'uris': [for (final i in items) i.uri],
          }) ??
          false;
    } on PlatformException catch (e) {
      if (e.code == 'unsupported') rethrow;
      AppLogger.warning('Media', 'delete failed: ${e.code}');
      return false;
    }
  }

  @override
  Future<String?> fingerprint(MediaItem item) async {
    try {
      return await _channel.invokeMethod<String>('fingerprint', {
        'uri': item.uri,
      });
    } on PlatformException {
      return null;
    }
  }

  /// Lets the user pick any file (e.g. a subtitle). Null if cancelled.
  static Future<({String uri, String name})?> pickFile() async {
    final m = await _channel.invokeMapMethod<String, Object?>('pickFile');
    if (m == null) return null;
    return (uri: m['uri']! as String, name: (m['name'] as String?) ?? '');
  }

  static Future<String> readText(String uri) async =>
      await _channel.invokeMethod<String>('readText', {'uri': uri}) ?? '';

  @override
  Future<Uint8List?> thumbnail(MediaItem item, int size) => _bytes(
    'thumbnail',
    {'uri': item.uri, 'kind': item.kind.name, 'size': size},
  );

  @override
  Future<Uint8List?> image(MediaItem item, int maxSide) =>
      _bytes('image', {'uri': item.uri, 'maxSide': maxSide});

  Future<Uint8List?> _bytes(String method, Map<String, Object> args) async {
    try {
      return await _channel.invokeMethod<Uint8List>(method, args);
    } on PlatformException catch (e) {
      AppLogger.warning('Media', '$method failed: ${e.code}');
      return null;
    }
  }
}

final mediaSourceProvider = Provider<MediaSource>((ref) => MediaStoreSource());

/// Bounded in-memory cache of decoded previews, shared by every list so
/// scrolling back never re-decodes.
class ThumbnailCache {
  ThumbnailCache(this._source, {this.capacity = 400});

  final MediaSource _source;
  final int capacity;
  // Map literals are insertion-ordered LinkedHashMaps: oldest key first.
  final _entries = <String, Future<Uint8List?>>{};

  Future<Uint8List?> get(MediaItem item, int size) {
    final key = '${item.uri}@$size';
    final hit = _entries.remove(key);
    if (hit != null) return _entries[key] = hit;
    final future = _source.thumbnail(item, size);
    _entries[key] = future;
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
    }
    return future;
  }

  void clear() => _entries.clear();
}

final thumbnailCacheProvider = Provider<ThumbnailCache>(
  (ref) => ThumbnailCache(ref.watch(mediaSourceProvider)),
);
