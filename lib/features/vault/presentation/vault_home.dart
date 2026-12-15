import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../../core/widgets/state_message.dart';
import '../../library/data/media_source.dart';
import '../../library/domain/media_item.dart';
import '../../player/presentation/video_player_screen.dart';
import '../data/vault_lock_service.dart';
import '../data/vault_repository.dart';
import 'vault_screen.dart';
import 'vault_session.dart';

/// Vault contents for the current unlock; reloaded after every change.
final vaultContentsProvider = FutureProvider.autoDispose<VaultContents>((ref) {
  final unlocked = ref.watch(
    vaultSessionProvider.select((s) => s.state == VaultLockState.unlocked),
  );
  if (!unlocked) return const VaultContents();
  return ref.watch(vaultRepositoryProvider).list();
});

/// Decrypted previews, in memory only, dropped when the vault locks.
final _thumbCacheProvider =
    Provider.autoDispose<Map<String, Future<Uint8List?>>>((ref) {
      ref.watch(vaultSessionProvider.select((s) => s.state));
      return {};
    });

class VaultHome extends ConsumerStatefulWidget {
  const VaultHome({super.key});

  @override
  ConsumerState<VaultHome> createState() => _VaultHomeState();
}

class _VaultHomeState extends ConsumerState<VaultHome> {
  VaultCategory _category = VaultCategory.all;

  /// null = all folders, '' = not in a folder, else folder id.
  String? _folder;
  final _selected = <String>{};

  VaultRepository get _repo => ref.read(vaultRepositoryProvider);
  VaultSessionController get _session =>
      ref.read(vaultSessionProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Library items the user chose to "Move to Private Vault".
    final pending = ref.read(pendingVaultImportProvider);
    if (pending.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(pendingVaultImportProvider.notifier).clear();
        unawaited(
          _import(
            () => _repo.importUris(
              [for (final i in pending) i.uri],
              folder: _folderForImport,
              opId: _opId(),
            ),
          ),
        );
      });
    }
  }

  String _opId() => DateTime.now().microsecondsSinceEpoch.toString();

  String? get _folderForImport =>
      _folder == null || _folder!.isEmpty ? null : _folder;

  void _reload() => ref.invalidate(vaultContentsProvider);

  Future<void> _addFiles() async {
    final opId = _opId();
    await _import(
      () => _session.whileExternal(
        () => _repo.pickAndImport(folder: _folderForImport, opId: opId),
      ),
      opId: opId,
    );
  }

  /// Runs an import with a progress dialog, then offers to delete originals.
  Future<void> _import(
    Future<ImportResult?> Function() run, {
    String? opId,
  }) async {
    final progressOpen = Completer<void>();
    ImportResult? result;
    try {
      final future = run();
      // The picker may still be open; show progress once importing starts.
      final sub = _repo.progress.listen((p) {
        if (!progressOpen.isCompleted && mounted) {
          progressOpen.complete();
          unawaited(
            showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => _ImportDialog(
                progress: _repo.progress,
                onCancel: () => _repo.cancelImport(p.opId),
              ),
            ),
          );
        }
      });
      result = await future;
      await sub.cancel();
    } on PlatformException catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          e.code == 'locked' ? 'The vault locked.' : "Couldn't add the files.",
        );
      }
    } finally {
      if (progressOpen.isCompleted && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
    _reload();
    if (result == null || !mounted) return;
    final r = result;
    final parts = [
      '${r.imported.length} added',
      if (r.failed > 0) '${r.failed} failed',
      if (r.lowStorage) 'stopped: phone storage is almost full',
      if (r.cancelled) 'cancelled',
    ];
    showAppSnackBar(context, parts.join(' · '));
    if (r.sources.isNotEmpty) await _offerDeleteOriginals(r.sources);
  }

  Future<void> _offerDeleteOriginals(List<String> sources) async {
    final delete = await showConfirmDialog(
      context,
      title: 'Delete the originals?',
      message:
          'Encrypted copies are now in the vault. The original '
          '${sources.length == 1 ? 'file is' : '${sources.length} files are'} '
          'still in normal storage, where other apps can see them.',
      confirmLabel: 'Delete originals',
      cancelLabel: 'Keep',
      destructive: true,
    );
    if (!delete || !mounted) return;
    final r = await _session.whileExternal(() => _repo.deleteSources(sources));
    var deleted = r.deleted;
    if (r.needsConfirmation.isNotEmpty) {
      final items = [
        for (final u in r.needsConfirmation)
          MediaItem(
            uri: u,
            kind: MediaKind.image,
            name: '',
            dateAdded: DateTime(0),
          ),
      ];
      try {
        final ok = await _session.whileExternal(
          () => ref.read(mediaSourceProvider).delete(items),
        );
        if (ok) deleted += items.length;
      } on PlatformException {
        // Android 10 and older: no system delete dialog.
      }
    }
    if (!mounted) return;
    final left = sources.length - deleted;
    showAppSnackBar(
      context,
      left == 0
          ? 'Originals deleted.'
          : '$left original${left == 1 ? '' : 's'} could not be deleted. '
                'Delete ${left == 1 ? 'it' : 'them'} in your gallery or '
                'file manager.',
    );
  }

  Future<void> _open(VaultItem item, List<VaultItem> visible) async {
    _session.touch();
    switch (item.category) {
      case VaultCategory.photos:
        final photos = visible
            .where((i) => i.category == VaultCategory.photos)
            .toList();
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                _VaultPhotoViewer(items: photos, index: photos.indexOf(item)),
          ),
        );
      case VaultCategory.videos || VaultCategory.audio:
        try {
          final uri = await _repo.playbackUri(item);
          if (!mounted) return;
          await Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(
              builder: (_) => VideoPlayerScreen(
                request: PlaybackRequest(
                  [
                    MediaItem(
                      uri: uri,
                      kind: item.category == VaultCategory.videos
                          ? MediaKind.video
                          : MediaKind.audio,
                      name: item.name,
                      dateAdded: item.added,
                      size: item.size,
                      mimeType: item.mime,
                    ),
                  ],
                  0,
                  secure: true,
                ),
              ),
            ),
          );
        } on PlatformException {
          if (mounted) showAppSnackBar(context, "Couldn't open this file.");
        }
      case _:
        await _showDocument(item);
    }
  }

  Future<void> _showDocument(VaultItem item) async {
    final export = await showConfirmDialog(
      context,
      title: item.name,
      message:
          'Documents open in other apps, which would need a decrypted copy '
          'outside the vault. Export it to a folder you choose to open it.',
      confirmLabel: 'Export',
    );
    if (export) await _export([item.id]);
  }

  Future<void> _export(List<String> ids) async {
    final r = await _session.whileExternal(() => _repo.export(ids));
    if (r == null || !mounted) return;
    showAppSnackBar(
      context,
      r.failed == 0
          ? 'Exported ${r.exported} file${r.exported == 1 ? '' : 's'}. '
                'Exported copies are not encrypted.'
          : 'Exported ${r.exported}, ${r.failed} failed.',
    );
  }

  Future<void> _deleteSelected() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete ${_selected.length} permanently?',
      message:
          'The encrypted files are erased from this phone. There is no '
          'recycle bin and they cannot be recovered.',
      confirmLabel: 'Delete permanently',
      destructive: true,
    );
    if (!ok) return;
    await _repo.delete(_selected.toList());
    setState(_selected.clear);
    _reload();
  }

  Future<void> _moveSelected(List<VaultFolder> folders) async {
    final target = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.inbox_outlined),
              title: const Text('No folder'),
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final f in folders)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(f.name),
                onTap: () => Navigator.pop(context, f.id),
              ),
          ],
        ),
      ),
    );
    if (target == null) return;
    await _repo.moveItems(_selected.toList(), target.isEmpty ? null : target);
    setState(_selected.clear);
    _reload();
  }

  Future<void> _renameSelected(List<VaultItem> items) async {
    final item = items.firstWhere((i) => i.id == _selected.first);
    final name = await promptText(context, title: 'Rename', initial: item.name);
    if (name == null) return;
    await _repo.renameItem(item.id, name);
    setState(_selected.clear);
    _reload();
  }

  Future<void> _newFolder() async {
    final name = await promptText(context, title: 'New folder');
    if (name == null) return;
    final id = await _repo.createFolder(name);
    setState(() => _folder = id);
    _reload();
  }

  Future<void> _folderActions(VaultFolder folder) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename folder'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.folder_delete_outlined),
              title: const Text('Remove folder'),
              subtitle: const Text('Files in it are kept, outside any folder.'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == 'rename' && mounted) {
      final name = await promptText(
        context,
        title: 'Rename folder',
        initial: folder.name,
      );
      if (name != null) await _repo.renameFolder(folder.id, name);
    } else if (action == 'delete') {
      await _repo.deleteFolder(folder.id);
      setState(() => _folder = null);
    }
    _reload();
  }

  Future<void> _security() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const _SecuritySheet(),
  );

  @override
  Widget build(BuildContext context) {
    final contents = ref.watch(vaultContentsProvider);
    final palette = AppPalette.of(context);
    return contents.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => StateMessage(
        kind: StateKind.error,
        icon: Icons.error_outline_rounded,
        title: "Couldn't open the vault",
        message:
            'The vault index could not be decrypted. If this keeps happening '
            'the vault may be damaged.',
        primaryAction: StateAction(label: 'Try again', onPressed: _reload),
      ),
      data: (c) {
        final visible = c.items.where((i) {
          final byCategory =
              _category == VaultCategory.all || i.category == _category;
          final byFolder =
              _folder == null ||
              (_folder!.isEmpty ? i.folder == null : i.folder == _folder);
          return byCategory && byFolder;
        }).toList()..sort((a, b) => b.added.compareTo(a.added));
        final selecting = _selected.isNotEmpty;

        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: selecting
              ? null
              : FloatingActionButton.extended(
                  onPressed: _addFiles,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add files'),
                ),
          body: Column(
            children: [
              if (selecting)
                Material(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Clear selection',
                        onPressed: () => setState(_selected.clear),
                        icon: const Icon(Icons.close_rounded),
                      ),
                      Expanded(child: Text('${_selected.length} selected')),
                      if (_selected.length == 1)
                        IconButton(
                          tooltip: 'Rename',
                          onPressed: () => _renameSelected(c.items),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      IconButton(
                        tooltip: 'Move to folder',
                        onPressed: () => _moveSelected(c.folders),
                        icon: const Icon(Icons.drive_file_move_outlined),
                      ),
                      IconButton(
                        tooltip: 'Export (decrypt)',
                        onPressed: () => _export(_selected.toList()),
                        icon: const Icon(Icons.file_upload_outlined),
                      ),
                      IconButton(
                        tooltip: 'Delete permanently',
                        onPressed: _deleteSelected,
                        icon: const Icon(Icons.delete_forever_outlined),
                      ),
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.xs,
                    0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${c.items.length} encrypted '
                          'file${c.items.length == 1 ? '' : 's'} · '
                          '${formatBytes(c.items.fold(0, (s, i) => s + i.size))}',
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _security,
                        icon: const Icon(Icons.shield_outlined),
                        label: const Text('Security'),
                      ),
                    ],
                  ),
                ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  children: [
                    for (final cat in VaultCategory.values)
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.xs),
                        child: ChoiceChip(
                          label: Text(cat.label),
                          selected: _category == cat,
                          onSelected: (_) => setState(() => _category = cat),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  children: [
                    _FolderChip(
                      label: 'All folders',
                      selected: _folder == null,
                      onTap: () => setState(() => _folder = null),
                    ),
                    _FolderChip(
                      label: 'No folder',
                      selected: _folder == '',
                      onTap: () => setState(() => _folder = ''),
                    ),
                    for (final f in c.folders)
                      _FolderChip(
                        label: f.name,
                        icon: Icons.folder_outlined,
                        selected: _folder == f.id,
                        onTap: () => setState(() => _folder = f.id),
                        onLongPress: () => _folderActions(f),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.create_new_folder_outlined),
                      label: const Text('New folder'),
                      onPressed: _newFolder,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: visible.isEmpty
                    ? StateMessage(
                        icon: Icons.lock_outline_rounded,
                        title: c.items.isEmpty
                            ? 'Your vault is empty'
                            : 'Nothing here',
                        message: c.items.isEmpty
                            ? 'Add photos, videos, music or documents. They are '
                                  'encrypted on this phone with a key only '
                                  'your PIN or fingerprint can unlock.'
                            : 'No files match this category and folder.',
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.sm,
                          AppSpacing.xs,
                          AppSpacing.sm,
                          96,
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 140,
                              mainAxisSpacing: 6,
                              crossAxisSpacing: 6,
                              childAspectRatio: 0.82,
                            ),
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final item = visible[i];
                          final selected = _selected.contains(item.id);
                          return _VaultTile(
                            item: item,
                            selected: selected,
                            onTap: () {
                              if (selecting) {
                                setState(() {
                                  if (!_selected.remove(item.id)) {
                                    _selected.add(item.id);
                                  }
                                });
                              } else {
                                unawaited(_open(item, visible));
                              }
                            },
                            onLongPress: () =>
                                setState(() => _selected.add(item.id)),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Asks for a name. Returns null when cancelled or empty.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
}) async {
  final trimmed = await showTextPrompt(context, title: title, initial: initial);
  if (trimmed == null) return null;
  // Names may not contain path separators.
  return trimmed.replaceAll(RegExp(r'[/\\]'), '_');
}

class _FolderChip extends StatelessWidget {
  const _FolderChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.onLongPress,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.xs),
      child: GestureDetector(
        onLongPress: onLongPress,
        child: FilterChip(
          avatar: icon == null ? null : Icon(icon, size: 18),
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          tooltip: onLongPress == null ? null : 'Long-press for options',
        ),
      ),
    );
  }
}

class _VaultTile extends ConsumerWidget {
  const _VaultTile({
    required this.item,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final VaultItem item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final cache = ref.watch(_thumbCacheProvider);
    final previewable =
        item.category == VaultCategory.photos ||
        item.category == VaultCategory.videos;
    final future = previewable
        ? cache[item.id] ??= ref
              .read(vaultRepositoryProvider)
              .thumbnail(item, 256)
        : Future<Uint8List?>.value();
    final icon = switch (item.category) {
      VaultCategory.photos => Icons.image_outlined,
      VaultCategory.videos => Icons.movie_outlined,
      VaultCategory.audio => Icons.music_note_rounded,
      _ => Icons.description_outlined,
    };
    return Semantics(
      button: true,
      selected: selected,
      label: item.name,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.thumb),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.thumb),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FutureBuilder<Uint8List?>(
                      future: future,
                      builder: (context, snap) => snap.data == null
                          ? ColoredBox(
                              color: scheme.surfaceContainerHighest,
                              child: Icon(icon, color: scheme.onSurfaceVariant),
                            )
                          : Image.memory(
                              snap.data!,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                            ),
                    ),
                    if (item.category == VaultCategory.videos)
                      const Center(
                        child: Icon(
                          Icons.play_circle_fill_rounded,
                          color: Colors.white70,
                          size: 32,
                        ),
                      ),
                    if (selected)
                      ColoredBox(
                        color: scheme.primary.withValues(alpha: 0.35),
                        child: const Center(
                          child: Icon(
                            Icons.check_circle_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportDialog extends StatelessWidget {
  const _ImportDialog({required this.progress, required this.onCancel});

  final Stream<ImportProgress> progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Encrypting files'),
        content: StreamBuilder<ImportProgress>(
          stream: progress,
          builder: (context, snap) {
            final p = snap.data;
            final fraction = p == null || p.total <= 0
                ? null
                : (p.bytes / p.total).clamp(0.0, 1.0);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p == null
                      ? 'Starting…'
                      : 'File ${p.index + 1} of ${p.count} · '
                            '${formatBytes(p.bytes)}',
                ),
                const SizedBox(height: AppSpacing.md),
                LinearProgressIndicator(value: fraction),
              ],
            );
          },
        ),
        actions: [TextButton(onPressed: onCancel, child: const Text('Cancel'))],
      ),
    );
  }
}

class _SecuritySheet extends ConsumerWidget {
  const _SecuritySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(vaultSessionProvider);
    final controller = ref.read(vaultSessionProvider.notifier);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('How your files are protected'),
              subtitle: Text(
                'AES-256-GCM encryption on this phone. The key is unlocked by '
                'your PIN or fingerprint and erased from memory when the vault '
                'locks: after ${controller.idleTimeout.inSeconds >= 60 ? '${controller.idleTimeout.inMinutes} min' : '${controller.idleTimeout.inSeconds} s'} '
                'idle, when you leave this tab or switch apps. Screenshots are '
                'blocked while it is open.',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: const Text('Change PIN'),
              onTap: () async {
                Navigator.pop(context);
                await Navigator.of(context).push(
                  MaterialPageRoute<bool>(
                    builder: (_) => const ChangePinPage(),
                  ),
                );
              },
            ),
            if (session.biometricAvailable)
              SwitchListTile(
                secondary: const Icon(Icons.fingerprint),
                title: const Text('Unlock with fingerprint'),
                value: session.biometricEnabled,
                onChanged: (v) async {
                  final outcome = await controller.setBiometricEnabled(v);
                  if (outcome != BiometricOutcome.success && context.mounted) {
                    showAppSnackBar(context, 'Fingerprint not confirmed.');
                  }
                },
              )
            else
              const ListTile(
                leading: Icon(Icons.fingerprint),
                title: Text('Fingerprint unlock unavailable'),
                subtitle: Text(
                  'Needs a strong (class 3) fingerprint sensor with a '
                  'fingerprint enrolled in Android settings.',
                ),
              ),
            ListTile(
              leading: Icon(
                Icons.delete_forever_outlined,
                color: theme.colorScheme.error,
              ),
              title: Text(
                'Reset vault',
                style: TextStyle(color: theme.colorScheme.error),
              ),
              subtitle: const Text('Erases every file in the vault.'),
              onTap: () async {
                final reset = await showConfirmDialog(
                  context,
                  title: 'Reset the vault?',
                  message:
                      'This removes your PIN and fingerprint unlock and '
                      'permanently erases everything stored in the vault. '
                      'This cannot be undone.',
                  confirmLabel: 'Erase and reset',
                  destructive: true,
                );
                if (reset) {
                  await controller.resetVault();
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _VaultPhotoViewer extends ConsumerStatefulWidget {
  const _VaultPhotoViewer({required this.items, required this.index});

  final List<VaultItem> items;
  final int index;

  @override
  ConsumerState<_VaultPhotoViewer> createState() => _VaultPhotoViewerState();
}

class _VaultPhotoViewerState extends ConsumerState<_VaultPhotoViewer> {
  late final _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  final _bytes = <String, Future<Uint8List?>>{};

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Close as soon as the vault locks.
    ref.listen(vaultSessionProvider.select((s) => s.state), (_, s) {
      if (s != VaultLockState.unlocked) Navigator.of(context).pop();
    });
    final repo = ref.read(vaultRepositoryProvider);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.items[_index].name,
          style: const TextStyle(color: Colors.white),
        ),
      ),
      body: Listener(
        onPointerDown: (_) => ref.read(vaultSessionProvider.notifier).touch(),
        child: PageView.builder(
          controller: _pages,
          itemCount: widget.items.length,
          onPageChanged: (i) => setState(() => _index = i),
          itemBuilder: (context, i) {
            final item = widget.items[i];
            return FutureBuilder<Uint8List?>(
              future: _bytes[item.id] ??= repo.read(item.id),
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.data == null) {
                  return const Center(
                    child: Text(
                      "This photo can't be shown.",
                      style: TextStyle(color: Colors.white70),
                    ),
                  );
                }
                return InteractiveViewer(
                  maxScale: 6,
                  child: Center(
                    child: Image.memory(snap.data!, fit: BoxFit.contain),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
