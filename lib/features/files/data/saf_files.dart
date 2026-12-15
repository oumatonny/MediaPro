import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../library/domain/media_item.dart';

/// A file or folder inside a folder the user granted through the Storage
/// Access Framework. [tree] is the granted folder; [id] the document id.
@immutable
class DocEntry {
  const DocEntry({
    required this.tree,
    required this.id,
    required this.uri,
    required this.name,
    required this.mime,
    required this.isDir,
    this.size = 0,
    this.modified,
    this.canWrite = false,
    this.canDelete = false,
    this.canRename = false,
    this.canMove = false,
    this.hasThumb = false,
    this.writable = true,
  });

  factory DocEntry.fromMap(Map<Object?, Object?> m) {
    final modified = (m['modified'] as int?) ?? 0;
    return DocEntry(
      tree: m['tree']! as String,
      id: m['id']! as String,
      uri: m['uri']! as String,
      name: (m['name'] as String?) ?? '',
      mime: (m['mime'] as String?) ?? 'application/octet-stream',
      isDir: m['isDir'] == true,
      size: (m['size'] as int?) ?? 0,
      modified: modified > 0
          ? DateTime.fromMillisecondsSinceEpoch(modified)
          : null,
      canWrite: m['canWrite'] == true,
      canDelete: m['canDelete'] == true,
      canRename: m['canRename'] == true,
      canMove: m['canMove'] == true,
      hasThumb: m['hasThumb'] == true,
      writable: m['writable'] != false,
    );
  }

  final String tree;
  final String id;
  final String uri;
  final String name;
  final String mime;
  final bool isDir;
  final int size;
  final DateTime? modified;
  final bool canWrite;
  final bool canDelete;
  final bool canRename;
  final bool canMove;
  final bool hasThumb;

  /// For granted roots: whether write access was granted.
  final bool writable;

  bool get hidden => name.startsWith('.');
  bool get isZip =>
      mime == 'application/zip' || name.toLowerCase().endsWith('.zip');

  /// The library kind this file would open as, if any.
  MediaKind? get mediaKind {
    if (mime.startsWith('video/')) return MediaKind.video;
    if (mime.startsWith('audio/')) return MediaKind.audio;
    if (mime.startsWith('image/')) return MediaKind.image;
    return null;
  }

  MediaItem toMediaItem() => MediaItem(
    uri: uri,
    kind: mediaKind ?? MediaKind.video,
    name: name,
    dateAdded: modified ?? DateTime.now(),
    size: size,
    mimeType: mime,
  );

  @override
  bool operator ==(Object other) =>
      other is DocEntry && other.tree == tree && other.id == id;

  @override
  int get hashCode => Object.hash(tree, id);
}

/// Conflict handling when a file with the same name exists in the target.
enum ConflictMode { skip, replace, keepBoth }

/// Raised for failed file operations; [code] is safe to show.
class FileOpException implements Exception {
  const FileOpException(this.code);

  final String code;

  bool get cancelled => code == 'cancelled';
  bool get denied => code == 'denied';

  @override
  String toString() => 'FileOpException($code)';
}

/// Bytes processed so far by a running operation.
typedef OpProgress = ({String opId, int bytes});

/// File manager backend (Storage Access Framework, `mediapro/files`).
///
/// MediaPro never reads outside the folders the user picked; access can
/// be removed at any time from the Files tab.
class SafFilesService {
  SafFilesService() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        final m = call.arguments as Map<Object?, Object?>;
        _progress.add((
          opId: m['opId']! as String,
          bytes: (m['bytes'] as int?) ?? 0,
        ));
      }
    });
  }

  static const _channel = MethodChannel('mediapro/files');
  final _progress = StreamController<OpProgress>.broadcast();
  var _ops = 0;

  Stream<OpProgress> get progress => _progress.stream;

  String newOpId() => '${DateTime.now().microsecondsSinceEpoch}-${_ops++}';

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      AppLogger.warning('Files', '$method failed: ${e.code}');
      throw FileOpException(e.code);
    }
  }

  List<DocEntry> _entries(List<Object?>? list) => [
    for (final m in list ?? const <Object?>[])
      if (m is Map<Object?, Object?>) DocEntry.fromMap(m),
  ];

  /// Opens the system folder picker; null if the user backs out.
  Future<DocEntry?> pickRoot() async {
    final m = await _call<Map<Object?, Object?>>('pickRoot');
    return m == null ? null : DocEntry.fromMap(m);
  }

  Future<List<DocEntry>> roots() async =>
      _entries(await _call<List<Object?>>('roots'));

  Future<void> release(DocEntry root) =>
      _call<void>('release', {'tree': root.tree});

  Future<List<DocEntry>> list(DocEntry folder) async => _entries(
    await _call<List<Object?>>('list', {'tree': folder.tree, 'id': folder.id}),
  );

  Future<int> size(DocEntry entry) async =>
      await _call<int>('size', {'tree': entry.tree, 'id': entry.id}) ?? 0;

  Future<DocEntry> createDir(DocEntry parent, String name) async =>
      DocEntry.fromMap(
        (await _call<Map<Object?, Object?>>('createDir', {
          'tree': parent.tree,
          'parent': parent.id,
          'name': name,
        }))!,
      );

  Future<DocEntry> rename(DocEntry entry, String name) async =>
      DocEntry.fromMap(
        (await _call<Map<Object?, Object?>>('rename', {
          'tree': entry.tree,
          'id': entry.id,
          'name': name,
        }))!,
      );

  /// Permanently deletes [entry] (folders recursively). There is no trash.
  Future<void> delete(DocEntry entry) =>
      _call<void>('delete', {'tree': entry.tree, 'id': entry.id});

  /// Copies or moves [entry] from [sourceParent] into [target].
  /// Returns false if it was skipped because of a name conflict.
  Future<bool> transfer(
    DocEntry entry, {
    required DocEntry sourceParent,
    required DocEntry target,
    required bool move,
    required ConflictMode conflict,
    required String opId,
  }) async {
    final r = await _call<String>('transfer', {
      'tree': entry.tree,
      'id': entry.id,
      'sourceParent': sourceParent.id,
      'targetTree': target.tree,
      'targetParent': target.id,
      'move': move,
      'conflict': conflict.name,
      'opId': opId,
    });
    return r != 'skipped';
  }

  Future<DocEntry> zip(
    List<DocEntry> entries,
    DocEntry parent,
    String name,
    String opId,
  ) async => DocEntry.fromMap(
    (await _call<Map<Object?, Object?>>('zip', {
      'tree': parent.tree,
      'ids': [for (final e in entries) e.id],
      'parent': parent.id,
      'name': name,
      'opId': opId,
    }))!,
  );

  Future<DocEntry> unzip(
    DocEntry archive,
    DocEntry parent,
    String opId,
  ) async => DocEntry.fromMap(
    (await _call<Map<Object?, Object?>>('unzip', {
      'tree': parent.tree,
      'id': archive.id,
      'parent': parent.id,
      'opId': opId,
    }))!,
  );

  Future<void> cancel(String opId) => _call<void>('cancel', {'opId': opId});

  /// Forgets a finished operation's cancel flag.
  Future<void> finish(String opId) => _call<void>('finish', {'opId': opId});

  /// Name search below [folder] (bounded to a few hundred results).
  Future<List<DocEntry>> search(DocEntry folder, String query) async =>
      _entries(
        await _call<List<Object?>>('search', {
          'tree': folder.tree,
          'id': folder.id,
          'query': query,
        }),
      );

  Future<Uint8List?> thumbnail(DocEntry entry, {int size = 256}) async {
    try {
      return await _call<Uint8List>('thumbnail', {
        'uri': entry.uri,
        'size': size,
      });
    } on FileOpException {
      return null;
    }
  }
}

final safFilesProvider = Provider<SafFilesService>((ref) => SafFilesService());

/// Folders the user has granted, refreshed after changes.
final grantedRootsProvider = FutureProvider<List<DocEntry>>(
  (ref) => ref.watch(safFilesProvider).roots(),
);
