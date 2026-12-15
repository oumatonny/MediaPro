import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum VaultCategory {
  all('All'),
  photos('Photos'),
  videos('Videos'),
  audio('Audio'),
  documents('Documents');

  const VaultCategory(this.label);
  final String label;
}

@immutable
class VaultItem {
  const VaultItem({
    required this.id,
    required this.name,
    required this.mime,
    required this.size,
    required this.added,
    this.folder,
  });

  factory VaultItem.fromMap(Map<Object?, Object?> m) => VaultItem(
    id: m['id']! as String,
    name: (m['name'] as String?) ?? 'Untitled',
    mime: (m['mime'] as String?) ?? 'application/octet-stream',
    size: (m['size'] as int?) ?? 0,
    added: DateTime.fromMillisecondsSinceEpoch((m['added'] as int?) ?? 0),
    folder: m['folder'] as String?,
  );

  final String id;
  final String name;
  final String mime;
  final int size;
  final DateTime added;
  final String? folder;

  VaultCategory get category {
    if (mime.startsWith('image/')) return VaultCategory.photos;
    if (mime.startsWith('video/')) return VaultCategory.videos;
    if (mime.startsWith('audio/')) return VaultCategory.audio;
    return VaultCategory.documents;
  }
}

@immutable
class VaultFolder {
  const VaultFolder({required this.id, required this.name});

  final String id;
  final String name;
}

@immutable
class VaultContents {
  const VaultContents({this.folders = const [], this.items = const []});

  final List<VaultFolder> folders;
  final List<VaultItem> items;
}

@immutable
class ImportResult {
  const ImportResult({
    required this.imported,
    required this.sources,
    this.failed = 0,
    this.lowStorage = false,
    this.cancelled = false,
  });

  final List<VaultItem> imported;

  /// URIs of the originals that were imported (to offer deleting them).
  final List<String> sources;
  final int failed;
  final bool lowStorage;
  final bool cancelled;
}

@immutable
class ImportProgress {
  const ImportProgress(
    this.opId,
    this.index,
    this.count,
    this.bytes,
    this.total,
  );

  final String opId;
  final int index;
  final int count;
  final int bytes;

  /// -1 when the size is unknown.
  final int total;
}

/// Encrypted vault contents (see `VaultStore.kt`). Every call fails with
/// a `locked` PlatformException while the vault is locked.
abstract class VaultRepository {
  Future<VaultContents> list();
  Future<int> usage();
  Future<String> createFolder(String name);
  Future<void> renameFolder(String id, String name);
  Future<void> deleteFolder(String id);
  Future<void> moveItems(List<String> ids, String? folder);
  Future<void> renameItem(String id, String name);

  /// Permanently deletes the encrypted files.
  Future<void> delete(List<String> ids);

  /// Opens the system picker and encrypts the chosen files. Null if the
  /// picker was cancelled.
  Future<ImportResult?> pickAndImport({String? folder, required String opId});
  Future<ImportResult> importUris(
    List<String> uris, {
    String? folder,
    required String opId,
  });
  Future<void> cancelImport(String opId);
  Stream<ImportProgress> get progress;

  /// Deletes imported originals where the provider allows it. Returns the
  /// count deleted and library URIs that need Android's confirmation.
  Future<({int deleted, List<String> needsConfirmation})> deleteSources(
    List<String> uris,
  );

  /// Decrypts items into a folder the user picks. Null if cancelled.
  Future<({int exported, int failed})?> export(List<String> ids);
  Future<Uint8List?> read(String id);
  Future<Uint8List?> thumbnail(VaultItem item, int size);

  /// Content URI that streams the decrypted item while unlocked.
  Future<String> playbackUri(VaultItem item);
}

class ChannelVaultRepository implements VaultRepository {
  ChannelVaultRepository() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        final m = call.arguments as Map<Object?, Object?>;
        _progress.add(
          ImportProgress(
            m['opId']! as String,
            (m['index'] as int?) ?? 0,
            (m['count'] as int?) ?? 1,
            (m['bytes'] as int?) ?? 0,
            (m['total'] as int?) ?? -1,
          ),
        );
      }
    });
  }

  static const _channel = MethodChannel('mediapro/vault');
  final _progress = StreamController<ImportProgress>.broadcast();

  @override
  Stream<ImportProgress> get progress => _progress.stream;

  @override
  Future<VaultContents> list() async {
    final m = await _channel.invokeMapMethod<String, Object?>('list');
    return VaultContents(
      folders: [
        for (final f in (m?['folders'] as List?) ?? const [])
          VaultFolder(
            id: (f as Map)['id']! as String,
            name: (f['name'] as String?) ?? 'Folder',
          ),
      ],
      items: [
        for (final i in (m?['items'] as List?) ?? const [])
          VaultItem.fromMap(i as Map<Object?, Object?>),
      ],
    );
  }

  @override
  Future<int> usage() async => await _channel.invokeMethod<int>('usage') ?? 0;

  @override
  Future<String> createFolder(String name) async =>
      (await _channel.invokeMethod<String>('createFolder', {'name': name}))!;

  @override
  Future<void> renameFolder(String id, String name) =>
      _channel.invokeMethod('renameFolder', {'id': id, 'name': name});

  @override
  Future<void> deleteFolder(String id) =>
      _channel.invokeMethod('deleteFolder', {'id': id});

  @override
  Future<void> moveItems(List<String> ids, String? folder) =>
      _channel.invokeMethod('moveItems', {'ids': ids, 'folder': folder});

  @override
  Future<void> renameItem(String id, String name) =>
      _channel.invokeMethod('renameItem', {'id': id, 'name': name});

  @override
  Future<void> delete(List<String> ids) =>
      _channel.invokeMethod('delete', {'ids': ids});

  ImportResult _result(Map<String, Object?> m) => ImportResult(
    imported: [
      for (final i in (m['imported'] as List?) ?? const [])
        VaultItem.fromMap(i as Map<Object?, Object?>),
    ],
    sources: [for (final s in (m['sources'] as List?) ?? const []) s as String],
    failed: (m['failed'] as int?) ?? 0,
    lowStorage: m['lowStorage'] == true,
    cancelled: m['cancelled'] == true,
  );

  @override
  Future<ImportResult?> pickAndImport({
    String? folder,
    required String opId,
  }) async {
    final m = await _channel.invokeMapMethod<String, Object?>('pickAndImport', {
      'folder': folder,
      'opId': opId,
    });
    return m == null ? null : _result(m);
  }

  @override
  Future<ImportResult> importUris(
    List<String> uris, {
    String? folder,
    required String opId,
  }) async {
    final m = await _channel.invokeMapMethod<String, Object?>('importUris', {
      'uris': uris,
      'folder': folder,
      'opId': opId,
    });
    return _result(m ?? const {});
  }

  @override
  Future<void> cancelImport(String opId) =>
      _channel.invokeMethod('cancelImport', {'opId': opId});

  @override
  Future<({int deleted, List<String> needsConfirmation})> deleteSources(
    List<String> uris,
  ) async {
    final m = await _channel.invokeMapMethod<String, Object?>('deleteSources', {
      'uris': uris,
    });
    return (
      deleted: (m?['deleted'] as int?) ?? 0,
      needsConfirmation: [
        for (final u in (m?['needsConfirmation'] as List?) ?? const [])
          u as String,
      ],
    );
  }

  @override
  Future<({int exported, int failed})?> export(List<String> ids) async {
    final m = await _channel.invokeMapMethod<String, Object?>('export', {
      'ids': ids,
    });
    if (m == null) return null;
    return (
      exported: (m['exported'] as int?) ?? 0,
      failed: (m['failed'] as int?) ?? 0,
    );
  }

  @override
  Future<Uint8List?> read(String id) =>
      _channel.invokeMethod<Uint8List>('read', {'id': id});

  @override
  Future<Uint8List?> thumbnail(VaultItem item, int size) async {
    try {
      return await _channel.invokeMethod<Uint8List>('thumbnail', {
        'id': item.id,
        'mime': item.mime,
        'size': size,
      });
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<String> playbackUri(VaultItem item) async => (await _channel
      .invokeMethod<String>('uri', {'id': item.id, 'mime': item.mime}))!;
}

final vaultRepositoryProvider = Provider<VaultRepository>(
  (ref) => ChannelVaultRepository(),
);
