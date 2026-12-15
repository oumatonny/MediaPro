import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logging/app_logger.dart';

/// A user playlist. Tracks are content URIs.
@immutable
class Playlist {
  const Playlist({required this.id, required this.name, this.uris = const []});

  factory Playlist.fromJson(Map<String, Object?> j) => Playlist(
    id: j['id']! as String,
    name: j['name'] as String? ?? 'Playlist',
    uris: [for (final u in (j['uris'] as List?) ?? const []) u as String],
  );

  final String id;
  final String name;
  final List<String> uris;

  Playlist copyWith({String? name, List<String>? uris}) =>
      Playlist(id: id, name: name ?? this.name, uris: uris ?? this.uris);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'uris': uris};
}

/// Where a video was left off.
@immutable
class WatchEntry {
  const WatchEntry({
    required this.uri,
    required this.position,
    required this.duration,
    required this.at,
  });

  factory WatchEntry.fromJson(Map<String, Object?> j) => WatchEntry(
    uri: j['uri']! as String,
    position: Duration(milliseconds: (j['position'] as int?) ?? 0),
    duration: Duration(milliseconds: (j['duration'] as int?) ?? 0),
    at: DateTime.fromMillisecondsSinceEpoch((j['at'] as int?) ?? 0),
  );

  final String uri;
  final Duration position;
  final Duration duration;
  final DateTime at;

  /// Worth offering "resume": not at the very start or end.
  bool get resumable =>
      position > const Duration(seconds: 10) &&
      duration - position > const Duration(seconds: 10);

  Map<String, Object?> toJson() => {
    'uri': uri,
    'position': position.inMilliseconds,
    'duration': duration.inMilliseconds,
    'at': at.millisecondsSinceEpoch,
  };
}

/// Saved music queue, restored on the next launch.
@immutable
class SavedQueue {
  const SavedQueue({this.uris = const [], this.index = 0});

  factory SavedQueue.fromJson(Map<String, Object?> j) => SavedQueue(
    uris: [for (final u in (j['uris'] as List?) ?? const []) u as String],
    index: (j['index'] as int?) ?? 0,
  );

  final List<String> uris;
  final int index;

  Map<String, Object?> toJson() => {'uris': uris, 'index': index};
}

/// Library data the user creates: playlists, favourites, history, queue.
///
/// Stored as JSON in the app's private support directory. Only content
/// URIs of ordinary library media appear here, never vault items.
@immutable
class UserData {
  const UserData({
    this.playlists = const [],
    this.favourites = const {},
    this.recentlyPlayed = const [],
    this.watchHistory = const [],
    this.queue = const SavedQueue(),
  });

  /// Current file format. Bump it and add a step to [migrate] when the
  /// shape changes.
  static const schemaVersion = 2;
  static const maxRecent = 100;

  final List<Playlist> playlists;
  final Set<String> favourites;
  final List<String> recentlyPlayed;
  final List<WatchEntry> watchHistory;
  final SavedQueue queue;

  WatchEntry? watchOf(String uri) {
    for (final e in watchHistory) {
      if (e.uri == uri) return e;
    }
    return null;
  }

  UserData copyWith({
    List<Playlist>? playlists,
    Set<String>? favourites,
    List<String>? recentlyPlayed,
    List<WatchEntry>? watchHistory,
    SavedQueue? queue,
  }) => UserData(
    playlists: playlists ?? this.playlists,
    favourites: favourites ?? this.favourites,
    recentlyPlayed: recentlyPlayed ?? this.recentlyPlayed,
    watchHistory: watchHistory ?? this.watchHistory,
    queue: queue ?? this.queue,
  );

  Map<String, Object?> toJson() => {
    'schema': schemaVersion,
    'playlists': [for (final p in playlists) p.toJson()],
    'favourites': favourites.toList(),
    'recentlyPlayed': recentlyPlayed,
    'watchHistory': [for (final w in watchHistory) w.toJson()],
    'queue': queue.toJson(),
  };

  /// Upgrades JSON written by older versions to [schemaVersion].
  ///
  /// v1 stored `favourites` as a map of uri -> true and had no
  /// `watchHistory` or `queue`.
  static Map<String, Object?> migrate(Map<String, Object?> json) {
    var j = Map<String, Object?>.of(json);
    var version = (j['schema'] as int?) ?? 1;
    if (version > schemaVersion) {
      throw FormatException('Written by a newer MediaPro (schema $version)');
    }
    if (version == 1) {
      final fav = j['favourites'];
      if (fav is Map) {
        j['favourites'] = [
          for (final e in fav.entries)
            if (e.value == true) e.key,
        ];
      }
      j['watchHistory'] ??= <Object?>[];
      j['queue'] ??= <String, Object?>{};
      version = 2;
    }
    j = {...j, 'schema': version};
    return j;
  }

  factory UserData.fromJson(Map<String, Object?> raw) {
    final j = migrate(raw);
    List<Object?> list(String key) => (j[key] as List?) ?? const [];
    return UserData(
      playlists: [
        for (final p in list('playlists'))
          Playlist.fromJson((p! as Map).cast<String, Object?>()),
      ],
      favourites: {for (final f in list('favourites')) f! as String},
      recentlyPlayed: [for (final r in list('recentlyPlayed')) r! as String],
      watchHistory: [
        for (final w in list('watchHistory'))
          WatchEntry.fromJson((w! as Map).cast<String, Object?>()),
      ],
      queue: SavedQueue.fromJson(
        ((j['queue'] as Map?) ?? const {}).cast<String, Object?>(),
      ),
    );
  }
}

/// Reads and writes [UserData]. Writes are atomic (temp file + rename).
class UserDataStore {
  UserDataStore(this.file);

  /// In-memory store for tests.
  UserDataStore.memory() : file = null;

  final File? file;

  Future<UserData> load() async {
    final f = file;
    if (f == null || !f.existsSync()) return const UserData();
    try {
      final json = jsonDecode(await f.readAsString());
      return UserData.fromJson((json as Map).cast<String, Object?>());
    } on Object catch (e) {
      // Keep the unreadable file for diagnosis instead of overwriting it.
      AppLogger.error('UserData', 'Could not read saved data', e);
      try {
        await f.rename('${f.path}.unreadable');
      } on FileSystemException {
        // Ignore: starting with empty data is still correct.
      }
      return const UserData();
    }
  }

  Future<void> save(UserData data) async {
    final f = file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(jsonEncode(data.toJson()), flush: true);
    await tmp.rename(f.path);
  }
}

final userDataStoreProvider = Provider<UserDataStore>(
  (ref) => UserDataStore.memory(),
);

/// Initial data loaded before `runApp`; overridden in `main.dart`.
final initialUserDataProvider = Provider<UserData>((ref) => const UserData());

class UserDataController extends Notifier<UserData> {
  Timer? _saveTimer;

  @override
  UserData build() {
    ref.onDispose(() {
      _saveTimer?.cancel();
    });
    return ref.read(initialUserDataProvider);
  }

  void _set(UserData data) {
    state = data;
    _saveTimer?.cancel();
    // Batch rapid changes (e.g. position updates) into one write.
    _saveTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(
        ref.read(userDataStoreProvider).save(state).catchError((Object e) {
          AppLogger.error('UserData', 'Save failed', e);
        }),
      );
    });
  }

  // ---- favourites ----

  bool isFavourite(String uri) => state.favourites.contains(uri);

  void toggleFavourite(String uri) {
    final next = {...state.favourites};
    if (!next.remove(uri)) next.add(uri);
    _set(state.copyWith(favourites: next));
  }

  // ---- recently played ----

  void markPlayed(String uri) {
    final next = [uri, ...state.recentlyPlayed.where((u) => u != uri)];
    _set(
      state.copyWith(recentlyPlayed: next.take(UserData.maxRecent).toList()),
    );
  }

  void clearHistory() =>
      _set(state.copyWith(recentlyPlayed: const [], watchHistory: const []));

  // ---- video resume ----

  void saveWatch(String uri, Duration position, Duration duration) {
    final entry = WatchEntry(
      uri: uri,
      position: position,
      duration: duration,
      at: DateTime.now(),
    );
    final next = [entry, ...state.watchHistory.where((w) => w.uri != uri)];
    _set(state.copyWith(watchHistory: next.take(200).toList()));
  }

  // ---- queue ----

  void saveQueue(List<String> uris, int index) => _set(
    state.copyWith(
      queue: SavedQueue(uris: uris, index: index),
    ),
  );

  // ---- playlists ----

  String createPlaylist(String name, [List<String> uris = const []]) {
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    _set(
      state.copyWith(
        playlists: [
          ...state.playlists,
          Playlist(id: id, name: name, uris: uris),
        ],
      ),
    );
    return id;
  }

  void renamePlaylist(String id, String name) =>
      _update(id, (p) => p.copyWith(name: name));

  void deletePlaylist(String id) => _set(
    state.copyWith(
      playlists: state.playlists.where((p) => p.id != id).toList(),
    ),
  );

  /// Adds tracks, skipping ones already in the playlist.
  void addToPlaylist(String id, List<String> uris) => _update(
    id,
    (p) => p.copyWith(
      uris: [...p.uris, ...uris.where((u) => !p.uris.contains(u))],
    ),
  );

  void removeFromPlaylist(String id, int index) =>
      _update(id, (p) => p.copyWith(uris: [...p.uris]..removeAt(index)));

  /// Moves the track at [from] so it ends up at index [to].
  void reorderPlaylist(String id, int from, int to) => _update(id, (p) {
    final uris = [...p.uris];
    final item = uris.removeAt(from);
    uris.insert(to.clamp(0, uris.length), item);
    return p.copyWith(uris: uris);
  });

  void _update(String id, Playlist Function(Playlist) change) => _set(
    state.copyWith(
      playlists: [for (final p in state.playlists) p.id == id ? change(p) : p],
    ),
  );
}

final userDataProvider = NotifierProvider<UserDataController, UserData>(
  UserDataController.new,
);
