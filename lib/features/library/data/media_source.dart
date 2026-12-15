import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/media_item.dart';

/// Reads the device media index. Abstract so tests can supply fixed data.
abstract class MediaSource {
  Future<List<MediaItem>> query(MediaKind kind);

  /// JPEG preview about [size] px, or null when there is none.
  Future<Uint8List?> thumbnail(MediaItem item, int size);

  /// Full photo scaled to at most [maxSide] px, or null if unreadable.
  Future<Uint8List?> image(MediaItem item, int maxSide);
}

class MediaStoreSource implements MediaSource {
  static const _channel = MethodChannel('mediapro/media');

  @override
  Future<List<MediaItem>> query(MediaKind kind) async {
    final rows = await _channel.invokeListMethod<Object?>('query', {
      'kind': kind.name,
    });
    return [
      for (final row in rows ?? const <Object?>[])
        if (row is Map) MediaItem.fromMap(kind, row),
    ];
  }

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
