import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/permissions/permission_service.dart';
import '../data/media_source.dart';
import '../domain/media_item.dart';

/// Snapshot of the device media the app is allowed to see.
class MediaLibrary {
  MediaLibrary({
    required this.access,
    this.videos = const [],
    this.audio = const [],
    this.images = const [],
  });

  final AccessStatus access;
  final List<MediaItem> videos;
  final List<MediaItem> audio;
  final List<MediaItem> images;

  bool get hasAccess =>
      access == AccessStatus.granted || access == AccessStatus.partial;

  bool get isEmpty => videos.isEmpty && audio.isEmpty && images.isEmpty;

  List<MediaItem> of(MediaKind kind) => switch (kind) {
    MediaKind.video => videos,
    MediaKind.audio => audio,
    MediaKind.image => images,
  };

  /// Folders that contain at least one media item, newest activity first.
  late final List<MediaFolder> folders = () {
    final groups = <String, List<MediaItem>>{};
    for (final item in [...videos, ...audio, ...images]) {
      (groups[item.folderKey] ??= []).add(item);
    }
    final result = [
      for (final entry in groups.entries)
        MediaFolder(
          key: entry.key,
          name: entry.value.first.folderName,
          path: entry.value.first.folder,
          onSdCard: entry.value.first.isOnSdCard,
          items: sortAndFilter(entry.value),
        ),
    ]..sort((a, b) => b.latest.compareTo(a.latest));
    return result;
  }();
}

/// The media library. Invalidate it to rescan (on resume, after a
/// permission change, or on pull-to-refresh).
final mediaLibraryProvider = FutureProvider<MediaLibrary>((ref) async {
  final access = await ref.watch(permissionServiceProvider).mediaStatus();
  final library = MediaLibrary(access: access);
  if (!library.hasAccess) return library;

  final source = ref.watch(mediaSourceProvider);
  var failures = 0;
  Future<List<MediaItem>> load(MediaKind kind) async {
    try {
      return await source.query(kind);
    } on PlatformException catch (e) {
      // With partial access (e.g. photos allowed, music not) one type can be
      // refused while the others still load.
      AppLogger.warning('Library', 'query ${kind.name} failed: ${e.code}');
      failures++;
      return const [];
    }
  }

  final results = await Future.wait([
    load(MediaKind.video),
    load(MediaKind.audio),
    load(MediaKind.image),
  ]);
  if (failures == 3) {
    throw StateError('The media library could not be read.');
  }
  return MediaLibrary(
    access: access,
    videos: results[0],
    audio: results[1],
    images: results[2],
  );
});

/// Asks for media access and rescans. Opens Android settings instead when
/// the permission can no longer be requested in-app.
Future<void> requestMediaAccess(WidgetRef ref) async {
  final permissions = ref.read(permissionServiceProvider);
  final current = await permissions.mediaStatus();
  if (current == AccessStatus.permanentlyDenied) {
    await permissions.openSystemSettings();
  } else {
    await permissions.requestMedia();
  }
  ref
    ..invalidate(mediaLibraryProvider)
    ..invalidate(accessStatusProvider);
}
