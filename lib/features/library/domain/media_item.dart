import 'package:flutter/foundation.dart';

enum MediaKind { video, audio, image }

/// One entry from Android's shared media index.
@immutable
class MediaItem {
  const MediaItem({
    required this.uri,
    required this.kind,
    required this.name,
    required this.dateAdded,
    this.title,
    this.size = 0,
    this.duration = Duration.zero,
    this.width = 0,
    this.height = 0,
    this.mimeType,
    this.folder = '',
    this.volume = 'external_primary',
    this.artist,
    this.album,
  });

  /// A video streamed over HTTPS (Player → Open network stream).
  factory MediaItem.network(Uri url) => MediaItem(
    uri: url.toString(),
    kind: MediaKind.video,
    name: url.pathSegments.isNotEmpty && url.pathSegments.last.isNotEmpty
        ? Uri.decodeComponent(url.pathSegments.last)
        : url.host,
    dateAdded: DateTime.now(),
    folder: url.host,
  );

  bool get isNetwork => uri.startsWith('https://');

  factory MediaItem.fromMap(MediaKind kind, Map<Object?, Object?> map) {
    int asInt(Object? v) => v is int ? v : 0;
    String? asText(Object? v) {
      final s = v is String ? v.trim() : null;
      // MediaStore reports missing tags as "<unknown>".
      return s == null || s.isEmpty || s == '<unknown>' ? null : s;
    }

    return MediaItem(
      uri: map['uri']! as String,
      kind: kind,
      name: asText(map['name']) ?? 'Untitled',
      title: asText(map['title']),
      size: asInt(map['size']),
      dateAdded: DateTime.fromMillisecondsSinceEpoch(
        asInt(map['dateAdded']) * 1000,
      ),
      duration: Duration(milliseconds: asInt(map['duration'])),
      width: asInt(map['width']),
      height: asInt(map['height']),
      mimeType: asText(map['mime']),
      folder: asText(map['folder']) ?? '',
      volume: asText(map['volume']) ?? 'external_primary',
      artist: asText(map['artist']),
      album: asText(map['album']),
    );
  }

  /// Inverse of [MediaItem.fromMap], for the local library cache.
  Map<String, Object?> toMap() => {
    'uri': uri,
    'name': name,
    'title': title,
    'size': size,
    'dateAdded': dateAdded.millisecondsSinceEpoch ~/ 1000,
    'duration': duration.inMilliseconds,
    'width': width,
    'height': height,
    'mime': mimeType,
    'folder': folder,
    'volume': volume,
    'artist': artist,
    'album': album,
  };

  /// `content://` URI; the only handle the app keeps for a file.
  final String uri;
  final MediaKind kind;

  /// File name, e.g. `holiday.mp4`.
  final String name;

  /// Tagged title (songs), if any.
  final String? title;
  final int size;
  final DateTime dateAdded;
  final Duration duration;
  final int width;
  final int height;
  final String? mimeType;

  /// Path relative to the storage root, e.g. `DCIM/Camera`.
  final String folder;
  final String volume;
  final String? artist;
  final String? album;

  /// Title for display: the song tag, else the file name without extension.
  String get displayTitle {
    if (kind == MediaKind.audio && title != null) return title!;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  String get folderName {
    if (folder.isEmpty) return 'Storage root';
    return folder.split('/').lastWhere((s) => s.isNotEmpty, orElse: () => '');
  }

  /// Identifies the folder across storage volumes (phone vs SD card).
  String get folderKey => '$volume:$folder';

  bool get isOnSdCard => volume != 'external_primary' && volume != 'external';

  @override
  bool operator ==(Object other) => other is MediaItem && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;
}

/// A folder that contains media, built from the items' paths.
@immutable
class MediaFolder {
  const MediaFolder({
    required this.key,
    required this.name,
    required this.path,
    required this.items,
    required this.onSdCard,
  });

  final String key;
  final String name;
  final String path;
  final List<MediaItem> items;
  final bool onSdCard;

  int count(MediaKind kind) => items.where((i) => i.kind == kind).length;

  DateTime get latest =>
      items.map((i) => i.dateAdded).reduce((a, b) => a.isAfter(b) ? a : b);
}

/// What to open in a full-screen viewer: a list and the starting position.
@immutable
class PlaybackRequest {
  const PlaybackRequest(this.items, this.index, {this.secure = false});

  final List<MediaItem> items;
  final int index;

  /// Vault content: no history, no picture-in-picture, closes on lock.
  final bool secure;
}

enum MediaSort {
  newest('Newest first'),
  oldest('Oldest first'),
  name('Name (A–Z)'),
  largest('Largest first'),
  longest('Longest first');

  const MediaSort(this.label);
  final String label;
}

List<MediaItem> sortAndFilter(
  List<MediaItem> items, {
  MediaSort sort = MediaSort.newest,
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  final result = q.isEmpty
      ? [...items]
      : items
            .where(
              (i) =>
                  i.name.toLowerCase().contains(q) ||
                  (i.title?.toLowerCase().contains(q) ?? false) ||
                  (i.artist?.toLowerCase().contains(q) ?? false) ||
                  (i.album?.toLowerCase().contains(q) ?? false),
            )
            .toList();
  int byName(MediaItem a, MediaItem b) =>
      a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase());
  result.sort(switch (sort) {
    MediaSort.newest => (a, b) => b.dateAdded.compareTo(a.dateAdded),
    MediaSort.oldest => (a, b) => a.dateAdded.compareTo(b.dateAdded),
    MediaSort.name => byName,
    MediaSort.largest => (a, b) => b.size.compareTo(a.size),
    MediaSort.longest => (a, b) => b.duration.compareTo(a.duration),
  });
  return result;
}

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return unit == 0
      ? '$bytes B'
      : '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}

String formatDate(DateTime d) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}
