import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/permissions/permission_service.dart';
import '../../settings/application/app_settings.dart';
import '../data/media_source.dart';
import '../domain/media_item.dart';

/// Snapshot of the device media the app is allowed to see.
class MediaLibrary {
  MediaLibrary({
    required this.access,
    this.videos = const [],
    this.audio = const [],
    this.images = const [],
    this.fromCache = false,
  });

  final AccessStatus access;
  final List<MediaItem> videos;
  final List<MediaItem> audio;
  final List<MediaItem> images;

  /// Loaded from the saved copy; a fresh scan is on its way.
  final bool fromCache;

  bool get hasAccess =>
      access == AccessStatus.granted || access == AccessStatus.partial;

  bool get isEmpty => videos.isEmpty && audio.isEmpty && images.isEmpty;

  List<MediaItem> get all => [...videos, ...audio, ...images];

  List<MediaItem> of(MediaKind kind) => switch (kind) {
    MediaKind.video => videos,
    MediaKind.audio => audio,
    MediaKind.image => images,
  };

  late final Map<String, MediaItem> byUri = {for (final i in all) i.uri: i};

  /// Folders that contain at least one media item, newest activity first.
  late final List<MediaFolder> folders = () {
    final groups = <String, List<MediaItem>>{};
    for (final item in all) {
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

  Map<String, Object?> toJson() => {
    'version': 1,
    'videos': [for (final i in videos) i.toMap()],
    'audio': [for (final i in audio) i.toMap()],
    'images': [for (final i in images) i.toMap()],
  };

  static MediaLibrary? fromJson(Map<String, Object?> j, AccessStatus access) {
    if (j['version'] != 1) return null;
    List<MediaItem> list(String key, MediaKind kind) => [
      for (final m in (j[key] as List?) ?? const [])
        MediaItem.fromMap(kind, m! as Map<Object?, Object?>),
    ];
    return MediaLibrary(
      access: access,
      videos: list('videos', MediaKind.video),
      audio: list('audio', MediaKind.audio),
      images: list('images', MediaKind.image),
      fromCache: true,
    );
  }
}

/// Saved copy of the last scan, so the library shows instantly at launch.
/// Holds only what MediaStore reported (names, sizes, content URIs) in the
/// app's private storage; never vault data.
class LibraryCache {
  LibraryCache(this.file);
  LibraryCache.memory() : file = null;

  final File? file;
  Map<String, Object?>? _json;

  Future<void> load() async {
    final f = file;
    if (f == null || !f.existsSync()) return;
    try {
      _json = (jsonDecode(await f.readAsString()) as Map)
          .cast<String, Object?>();
    } on Object catch (e) {
      AppLogger.warning('Library', 'cache unreadable: ${e.runtimeType}');
      await clear();
    }
  }

  MediaLibrary? read(AccessStatus access) {
    final j = _json;
    if (j == null) return null;
    try {
      return MediaLibrary.fromJson(j, access);
    } on Object {
      return null;
    }
  }

  Future<void> write(MediaLibrary library) async {
    _json = library.toJson();
    final f = file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(jsonEncode(_json));
    await tmp.rename(f.path);
  }

  Future<void> clear() async {
    _json = null;
    final f = file;
    if (f != null && f.existsSync()) await f.delete();
  }

  int get sizeBytes {
    final f = file;
    return f != null && f.existsSync() ? f.lengthSync() : 0;
  }
}

final libraryCacheProvider = Provider<LibraryCache>(
  (ref) => LibraryCache.memory(),
);

/// Progress of the running scan, or null when idle.
@immutable
class ScanProgress {
  const ScanProgress(this.scanId, this.done, this.found);

  final String scanId;

  /// Media types finished (of 3).
  final int done;
  final int found;
}

class ScanProgressController extends Notifier<ScanProgress?> {
  @override
  ScanProgress? build() => null;

  void set(ScanProgress? value) => state = value;

  /// Stops the running scan; the previous results stay visible.
  Future<void> cancel() async {
    final current = state;
    if (current == null) return;
    await ref.read(mediaSourceProvider).cancelScan(current.scanId);
  }
}

final scanProgressProvider =
    NotifierProvider<ScanProgressController, ScanProgress?>(
      ScanProgressController.new,
    );

class _ScanCancelled implements Exception {}

/// The media library. Invalidate it to rescan (on resume, after a
/// permission change, or on pull-to-refresh).
final mediaLibraryProvider = FutureProvider<MediaLibrary>((ref) async {
  final minAudio = ref.watch(
    appSettingsProvider.select((s) => s.minAudioSeconds),
  );
  final source = ref.watch(mediaSourceProvider);
  final permissions = ref.watch(permissionServiceProvider);
  final cache = ref.read(libraryCacheProvider);
  final progress = ref.read(scanProgressProvider.notifier);
  final access = await permissions.mediaStatus();
  if (access != AccessStatus.granted && access != AccessStatus.partial) {
    return MediaLibrary(access: access);
  }
  final scanId = DateTime.now().microsecondsSinceEpoch.toString();
  var failures = 0;
  var done = 0;
  var found = 0;
  progress.set(ScanProgress(scanId, 0, 0));

  Future<List<MediaItem>> load(MediaKind kind) async {
    try {
      final items = await source.query(kind, scanId: scanId);
      found += items.length;
      progress.set(ScanProgress(scanId, ++done, found));
      return items;
    } on PlatformException catch (e) {
      if (e.code == 'cancelled') throw _ScanCancelled();
      // With partial access (e.g. photos allowed, music not) one type can be
      // refused while the others still load.
      AppLogger.warning('Library', 'query ${kind.name} failed: ${e.code}');
      failures++;
      progress.set(ScanProgress(scanId, ++done, found));
      return const [];
    }
  }

  try {
    final results = await Future.wait([
      load(MediaKind.video),
      load(MediaKind.audio),
      load(MediaKind.image),
    ]);
    if (failures == 3) {
      throw StateError('The media library could not be read.');
    }
    final audio = minAudio <= 0
        ? results[1]
        : results[1]
              .where((a) => a.duration >= Duration(seconds: minAudio))
              .toList();
    final library = MediaLibrary(
      access: access,
      videos: results[0],
      audio: audio,
      images: results[2],
    );
    unawaited(
      cache.write(library).catchError((Object e) {
        AppLogger.warning('Library', 'cache write failed: ${e.runtimeType}');
      }),
    );
    return library;
  } on _ScanCancelled {
    // Keep showing the last saved results.
    return cache.read(access) ?? MediaLibrary(access: access);
  } finally {
    progress.set(null);
  }
});

/// What screens show: the fresh scan, or the saved copy while scanning.
final visibleLibraryProvider = Provider<AsyncValue<MediaLibrary>>((ref) {
  final live = ref.watch(mediaLibraryProvider);
  if (live.hasValue || live.hasError) return live;
  final permission = ref.watch(accessStatusProvider).value?.media;
  if (permission == null ||
      permission == AccessStatus.denied ||
      permission == AccessStatus.permanentlyDenied) {
    return live;
  }
  final cached = ref.read(libraryCacheProvider).read(permission);
  return cached == null ? live : AsyncData(cached);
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
