import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/platform/platform_service.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../../core/widgets/state_message.dart';
import '../../library/domain/media_item.dart';
import '../../library/presentation/media_actions.dart';
import '../../library/presentation/open_media.dart';
import '../../settings/application/app_settings.dart';
import '../data/saf_files.dart';

/// Storage volumes, granted folders and storage tools (Files → Device).
class DeviceStorageView extends ConsumerWidget {
  const DeviceStorageView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roots = ref.watch(grantedRootsProvider);
    final volumes = ref.watch(storageVolumesProvider);
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);

    Future<void> addFolder() async {
      try {
        final root = await ref.read(safFilesProvider).pickRoot();
        if (root == null) return;
        ref.invalidate(grantedRootsProvider);
        if (context.mounted) {
          unawaited(context.push(AppRoutes.browse, extra: root));
        }
      } on FileOpException {
        if (context.mounted) {
          showAppSnackBar(context, "That folder couldn't be opened.");
        }
      }
    }

    return RefreshIndicator(
      onRefresh: () async {
        ref
          ..invalidate(grantedRootsProvider)
          ..invalidate(storageVolumesProvider);
        await ref.read(grantedRootsProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        children: [
          const _Header('Storage'),
          ...switch (volumes) {
            AsyncData(:final value) when value.isNotEmpty => [
              for (final v in value) _VolumeTile(volume: v),
            ],
            AsyncLoading() => [const LinearProgressIndicator()],
            _ => [
              const ListTile(title: Text('Storage figures are unavailable.')),
            ],
          },
          const _Header('Folders you opened'),
          ...switch (roots) {
            AsyncData(:final value) => [
              if (value.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  child: Text(
                    'To manage documents, downloads and other files, choose a '
                    'folder. Android asks you which folder MediaPro may use; '
                    'it never sees anything else.',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                ),
              for (final root in value)
                ListTile(
                  leading: Icon(Icons.folder_rounded, color: palette.warning),
                  title: Text(root.name.isEmpty ? 'Folder' : root.name),
                  subtitle: Text(
                    root.writable ? 'Can view and change' : 'View only',
                  ),
                  onTap: () => context.push(AppRoutes.browse, extra: root),
                  trailing: IconButton(
                    tooltip: 'Remove access',
                    icon: const Icon(Icons.link_off_rounded),
                    onPressed: () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'Remove access?',
                        message:
                            'MediaPro will no longer be able to open '
                            '"${root.name}". Your files stay where they are.',
                        confirmLabel: 'Remove',
                      );
                      if (!ok) return;
                      await ref.read(safFilesProvider).release(root);
                      ref.invalidate(grantedRootsProvider);
                    },
                  ),
                ),
            ],
            AsyncLoading() => [const LinearProgressIndicator()],
            _ => [const ListTile(title: Text("Couldn't read your folders."))],
          },
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: OutlinedButton.icon(
              onPressed: addFolder,
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Open a folder'),
            ),
          ),
          const _Header('Tools'),
          ListTile(
            leading: Icon(
              Icons.pie_chart_outline_rounded,
              color: theme.colorScheme.primary,
            ),
            title: const Text('Storage analyzer'),
            subtitle: const Text('What takes up space'),
            onTap: () => context.push(AppRoutes.analyzer),
          ),
          ListTile(
            leading: Icon(
              Icons.content_copy_rounded,
              color: theme.colorScheme.primary,
            ),
            title: const Text('Find duplicates'),
            subtitle: const Text('Identical videos, songs and photos'),
            onTap: () => context.push(AppRoutes.duplicates),
          ),
        ],
      ),
    );
  }
}

final storageVolumesProvider = FutureProvider<List<StorageVolume>>(
  (ref) => ref.watch(platformServiceProvider).storage(),
);

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.lg,
      AppSpacing.md,
      AppSpacing.xs,
    ),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    ),
  );
}

class _VolumeTile extends StatelessWidget {
  const _VolumeTile({required this.volume});

  final StorageVolume volume;

  @override
  Widget build(BuildContext context) {
    final total = volume.total;
    final free = volume.free;
    final used = total != null && free != null ? total - free : null;
    final palette = AppPalette.of(context);
    return ListTile(
      leading: Icon(
        volume.removable ? Icons.sd_card_outlined : Icons.smartphone_rounded,
      ),
      title: Text(volume.name),
      subtitle: used == null || total == null || total == 0
          ? const Text('Size not reported')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: used / total,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  semanticsLabel: 'Used space',
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatBytes(used)} used of ${formatBytes(total)} · '
                  '${formatBytes(free!)} free',
                  style: TextStyle(color: palette.textSecondary),
                ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Clipboard for copy / move

@immutable
class FileClipboard {
  const FileClipboard(this.entries, this.source, {required this.move});

  final List<DocEntry> entries;
  final DocEntry source;
  final bool move;
}

class FileClipboardController extends Notifier<FileClipboard?> {
  @override
  FileClipboard? build() => null;

  void set(FileClipboard? value) => state = value;
}

final fileClipboardProvider =
    NotifierProvider<FileClipboardController, FileClipboard?>(
      FileClipboardController.new,
    );

// ---------------------------------------------------------------------------
// Browser

enum _Layout { list, grid }

/// Browses a granted folder: breadcrumbs, list/grid, multi-select and file
/// operations.
class SafBrowserScreen extends ConsumerStatefulWidget {
  const SafBrowserScreen({super.key, required this.root});

  final DocEntry root;

  @override
  ConsumerState<SafBrowserScreen> createState() => _SafBrowserScreenState();
}

class _SafBrowserScreenState extends ConsumerState<SafBrowserScreen> {
  late final List<DocEntry> _path = [widget.root];
  List<DocEntry>? _entries;
  Object? _error;
  _Layout _layout = _Layout.list;
  final Set<DocEntry> _selected = {};
  String _query = '';
  List<DocEntry>? _results;
  bool _searching = false;

  DocEntry get _folder => _path.last;
  SafFilesService get _files => ref.read(safFilesProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final folder = _folder;
    setState(() {
      _entries = null;
      _error = null;
      _selected.clear();
    });
    try {
      final list = await _files.list(folder);
      list.sort((a, b) {
        if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      if (!mounted || _folder != folder) return;
      setState(() => _entries = list);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  void _enter(DocEntry dir) {
    _path.add(dir);
    _results = null;
    _query = '';
    unawaited(_load());
  }

  void _goTo(int depth) {
    if (depth >= _path.length - 1) return;
    _path.removeRange(depth + 1, _path.length);
    unawaited(_load());
  }

  Future<void> _search(String q) async {
    setState(() {
      _query = q;
      _results = null;
    });
    if (q.trim().length < 2) return;
    setState(() => _searching = true);
    try {
      final r = await _files.search(_folder, q.trim());
      if (mounted && _query == q) setState(() => _results = r);
    } on FileOpException {
      if (mounted) showAppSnackBar(context, 'Search failed.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _open(DocEntry e, List<DocEntry> visible) {
    if (e.isDir) return _enter(e);
    final kind = e.mediaKind;
    if (kind != null) {
      final same = [
        for (final v in visible)
          if (!v.isDir && v.mediaKind == kind) v.toMediaItem(),
      ];
      final index = same.indexWhere((m) => m.uri == e.uri);
      openMedia(context, ref, same, index < 0 ? 0 : index);
      return;
    }
    if (e.isZip && _folder.writable) {
      unawaited(_unzip(e));
      return;
    }
    unawaited(() async {
      final ok = await ref
          .read(platformServiceProvider)
          .openWith(e.uri, e.mime);
      if (!ok && mounted) {
        showAppSnackBar(context, 'No app on this phone can open ${e.name}.');
      }
    }());
  }

  Future<void> _createFolder() async {
    final name = await askName(context, title: 'New folder');
    if (name == null) return;
    if (!_validName(name)) return;
    try {
      await _files.createDir(_folder, name);
    } on FileOpException {
      if (mounted) showAppSnackBar(context, "The folder couldn't be created.");
    }
    await _load();
  }

  bool _validName(String name) {
    if (name.contains('/') || name == '.' || name == '..') {
      showAppSnackBar(context, 'Names cannot contain "/".');
      return false;
    }
    return true;
  }

  Future<void> _rename(DocEntry e) async {
    final name = await askName(context, title: 'Rename', initial: e.name);
    if (name == null || name == e.name || !_validName(name)) return;
    try {
      await _files.rename(e, name);
    } on FileOpException {
      if (mounted) showAppSnackBar(context, "${e.name} couldn't be renamed.");
    }
    await _load();
  }

  Future<void> _delete(List<DocEntry> entries) async {
    final what = entries.length == 1
        ? '"${entries.first.name}"'
        : '${entries.length} items';
    final ok = await showConfirmDialog(
      context,
      title: 'Delete $what?',
      message:
          'This permanently deletes $what from your phone'
          '${entries.any((e) => e.isDir) ? ', including everything inside' : ''}. '
          'There is no trash, so this cannot be undone.',
      confirmLabel: 'Delete permanently',
      destructive: true,
    );
    if (!ok) return;
    var failed = 0;
    for (final e in entries) {
      try {
        await _files.delete(e);
      } on FileOpException {
        failed++;
      }
    }
    if (mounted && failed > 0) {
      showAppSnackBar(
        context,
        "$failed of ${entries.length} couldn't be deleted.",
      );
    }
    await _load();
  }

  Future<void> _share(List<DocEntry> entries) async {
    final files = entries.where((e) => !e.isDir).toList();
    if (files.isEmpty) {
      showAppSnackBar(context, 'Folders cannot be shared. Zip them first.');
      return;
    }
    final mimes = files.map((e) => e.mime).toSet();
    final mime = mimes.length == 1
        ? mimes.first
        : (mimes.map((m) => m.split('/').first).toSet().length == 1
              ? '${mimes.first.split('/').first}/*'
              : '*/*');
    await ref.read(platformServiceProvider).share([
      for (final f in files) f.uri,
    ], mime);
  }

  Future<void> _paste() async {
    final clip = ref.read(fileClipboardProvider);
    if (clip == null) return;
    final target = _folder;
    if (clip.move && clip.source == target) {
      showAppSnackBar(context, 'Those items are already in this folder.');
      return;
    }
    for (final e in clip.entries) {
      if (e.isDir && _path.contains(e)) {
        showAppSnackBar(context, "A folder can't be put inside itself.");
        return;
      }
    }
    final existing = {for (final e in _entries ?? <DocEntry>[]) e.name};
    final clashes = clip.entries.where((e) => existing.contains(e.name));
    var mode = ConflictMode.keepBoth;
    if (clashes.isNotEmpty) {
      final chosen = await _askConflict(clashes.length);
      if (chosen == null) return;
      mode = chosen;
    }
    if (!mounted) return;
    final result = await runFileOperation(
      context,
      ref,
      title: clip.move ? 'Moving' : 'Copying',
      items: clip.entries,
      run: (e, opId) => _files.transfer(
        e,
        sourceParent: clip.source,
        target: target,
        move: clip.move,
        conflict: mode,
        opId: opId,
      ),
    );
    if (clip.move) ref.read(fileClipboardProvider.notifier).set(null);
    if (mounted) showAppSnackBar(context, result.summary(clip.move));
    await _load();
  }

  Future<ConflictMode?> _askConflict(int count) async {
    final mode = await showOptionsSheet<ConflictMode>(
      context,
      title: count == 1
          ? 'An item with the same name is already here'
          : '$count items have the same name as items already here',
      options: const [
        SheetOption(
          value: ConflictMode.keepBoth,
          label: 'Keep both',
          subtitle: 'New copies get a number added to the name',
          icon: Icons.library_add_outlined,
        ),
        SheetOption(
          value: ConflictMode.skip,
          label: 'Skip',
          subtitle: 'Leave the existing items as they are',
          icon: Icons.skip_next_outlined,
        ),
        SheetOption(
          value: ConflictMode.replace,
          label: 'Replace',
          subtitle: 'Permanently delete the existing items',
          icon: Icons.find_replace_rounded,
          destructive: true,
        ),
      ],
    );
    if (mode != ConflictMode.replace || !mounted) return mode;
    final sure = await showConfirmDialog(
      context,
      title: 'Replace existing items?',
      message:
          'The items already in this folder will be permanently deleted '
          'and replaced. This cannot be undone.',
      confirmLabel: 'Replace',
      destructive: true,
    );
    return sure ? mode : null;
  }

  Future<void> _zip(List<DocEntry> entries) async {
    final name = await askName(
      context,
      title: 'Create zip archive',
      initial: entries.length == 1 ? entries.first.name : 'Archive',
      action: 'Create',
    );
    if (name == null || !_validName(name) || !mounted) return;
    final result = await runFileOperation(
      context,
      ref,
      title: 'Zipping',
      items: [entries.first],
      run: (_, opId) async {
        await _files.zip(entries, _folder, name, opId);
        return true;
      },
    );
    if (mounted && result.failed > 0) {
      showAppSnackBar(context, "The archive couldn't be created.");
    }
    await _load();
  }

  Future<void> _unzip(DocEntry archive) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Extract ${archive.name}?',
      message: 'The files are extracted into a new folder next to it.',
      confirmLabel: 'Extract',
    );
    if (!ok || !mounted) return;
    final result = await runFileOperation(
      context,
      ref,
      title: 'Extracting',
      items: [archive],
      run: (e, opId) async {
        await _files.unzip(e, _folder, opId);
        return true;
      },
    );
    if (mounted && result.failed > 0) {
      showAppSnackBar(
        context,
        "The archive couldn't be extracted. It may be damaged, too large, "
        'or contain unsafe paths.',
      );
    }
    await _load();
  }

  Future<void> _details(DocEntry e) async {
    final size = e.isDir ? await _files.size(e).catchError((_) => -1) : e.size;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(e.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Type: ${e.isDir ? 'Folder' : e.mime}'),
            Text('Size: ${size < 0 ? 'Unknown' : formatBytes(size)}'),
            if (e.modified != null)
              Text('Modified: ${formatDate(e.modified!)}'),
            Text('Location: ${[for (final p in _path) p.name].join(' › ')}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _itemActions(DocEntry e, List<DocEntry> visible) async {
    final writable = _folder.writable;
    final action = await showOptionsSheet<String>(
      context,
      title: e.name,
      options: [
        SheetOption(
          value: 'open',
          label: 'Open',
          icon: e.isDir ? Icons.folder_open_rounded : Icons.open_in_new_rounded,
        ),
        if (!e.isDir)
          const SheetOption(
            value: 'share',
            label: 'Share',
            icon: Icons.share_outlined,
          ),
        const SheetOption(
          value: 'copy',
          label: 'Copy',
          icon: Icons.copy_rounded,
        ),
        if (writable && e.canDelete)
          const SheetOption(
            value: 'move',
            label: 'Move',
            icon: Icons.drive_file_move_outline,
          ),
        if (writable && e.canRename)
          const SheetOption(
            value: 'rename',
            label: 'Rename',
            icon: Icons.drive_file_rename_outline_rounded,
          ),
        if (writable)
          const SheetOption(
            value: 'zip',
            label: 'Compress to zip',
            icon: Icons.folder_zip_outlined,
          ),
        if (writable && e.isZip)
          const SheetOption(
            value: 'unzip',
            label: 'Extract here',
            icon: Icons.unarchive_outlined,
          ),
        const SheetOption(
          value: 'details',
          label: 'Details',
          icon: Icons.info_outline_rounded,
        ),
        if (writable && e.canDelete)
          const SheetOption(
            value: 'delete',
            label: 'Delete permanently',
            icon: Icons.delete_forever_outlined,
            destructive: true,
          ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'open':
        _open(e, visible);
      case 'share':
        await _share([e]);
      case 'copy' || 'move':
        _toClipboard([e], move: action == 'move');
      case 'rename':
        await _rename(e);
      case 'zip':
        await _zip([e]);
      case 'unzip':
        await _unzip(e);
      case 'details':
        await _details(e);
      case 'delete':
        await _delete([e]);
    }
  }

  void _toClipboard(List<DocEntry> entries, {required bool move}) {
    ref
        .read(fileClipboardProvider.notifier)
        .set(FileClipboard(List.of(entries), _folder, move: move));
    setState(_selected.clear);
    showAppSnackBar(
      context,
      '${entries.length == 1 ? entries.first.name : '${entries.length} items'} '
      'ready to ${move ? 'move' : 'copy'}. Open the target folder and tap Paste.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final showHidden = ref.watch(
      appSettingsProvider.select((s) => s.showHidden),
    );
    final clip = ref.watch(fileClipboardProvider);
    final all = _results ?? _entries;
    final visible = all == null
        ? null
        : [
            for (final e in all)
              if (showHidden || !e.hidden) e,
          ];
    final hasNomedia = _entries?.any((e) => e.name == '.nomedia') ?? false;
    final selecting = _selected.isNotEmpty;
    final writable = _folder.writable;

    return PopScope(
      canPop: _path.length == 1 && !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selecting) {
          setState(_selected.clear);
        } else {
          _goTo(_path.length - 2);
        }
      },
      child: Scaffold(
        appBar: selecting
            ? AppBar(
                leading: IconButton(
                  tooltip: 'Clear selection',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(_selected.clear),
                ),
                title: Text('${_selected.length} selected'),
                actions: [
                  IconButton(
                    tooltip: 'Select all',
                    icon: const Icon(Icons.select_all_rounded),
                    onPressed: () =>
                        setState(() => _selected.addAll(visible ?? [])),
                  ),
                  IconButton(
                    tooltip: 'Share',
                    icon: const Icon(Icons.share_outlined),
                    onPressed: () => _share(_selected.toList()),
                  ),
                  IconButton(
                    tooltip: 'Copy',
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () =>
                        _toClipboard(_selected.toList(), move: false),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    onSelected: (v) async {
                      final list = _selected.toList();
                      switch (v) {
                        case 'move':
                          _toClipboard(list, move: true);
                        case 'zip':
                          await _zip(list);
                        case 'delete':
                          await _delete(list);
                      }
                    },
                    itemBuilder: (context) => [
                      if (writable)
                        const PopupMenuItem(value: 'move', child: Text('Move')),
                      if (writable)
                        const PopupMenuItem(
                          value: 'zip',
                          child: Text('Compress to zip'),
                        ),
                      if (writable)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete permanently'),
                        ),
                    ],
                  ),
                ],
              )
            : AppBar(
                title: Text(widget.root.name),
                actions: [
                  IconButton(
                    tooltip: _layout == _Layout.list
                        ? 'Show as grid'
                        : 'Show as list',
                    icon: Icon(
                      _layout == _Layout.list
                          ? Icons.grid_view_rounded
                          : Icons.view_list_rounded,
                    ),
                    onPressed: () => setState(
                      () => _layout = _layout == _Layout.list
                          ? _Layout.grid
                          : _Layout.list,
                    ),
                  ),
                  if (writable)
                    IconButton(
                      tooltip: 'New folder',
                      icon: const Icon(Icons.create_new_folder_outlined),
                      onPressed: _createFolder,
                    ),
                ],
              ),
        floatingActionButton: clip != null && writable && !selecting
            ? FloatingActionButton.extended(
                onPressed: _paste,
                icon: const Icon(Icons.content_paste_rounded),
                label: Text(
                  '${clip.move ? 'Move' : 'Paste'} ${clip.entries.length} here',
                ),
              )
            : null,
        body: Column(
          children: [
            _Breadcrumbs(path: _path, onTap: _goTo),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: TextField(
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: 'Search in ${_folder.name}',
                  suffixIcon: _searching
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: _search,
                onChanged: (q) {
                  if (q.isEmpty) unawaited(_search(''));
                },
              ),
            ),
            if (hasNomedia && _results == null) const _NomediaBanner(),
            if (clip != null && !writable)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Text(
                  'This folder is view-only, so nothing can be pasted here.',
                ),
              ),
            Expanded(
              child: _error != null
                  ? StateMessage(
                      kind: StateKind.error,
                      icon: Icons.folder_off_outlined,
                      title: "This folder couldn't be opened",
                      message:
                          (_error is FileOpException &&
                              (_error! as FileOpException).denied)
                          ? 'Access to it was removed. Open it again from '
                                'the Files tab.'
                          : 'It may have been moved or deleted.',
                      primaryAction: StateAction(
                        label: 'Try again',
                        icon: Icons.refresh_rounded,
                        onPressed: _load,
                      ),
                    )
                  : visible == null
                  ? const Center(child: CircularProgressIndicator())
                  : visible.isEmpty
                  ? Center(
                      child: Text(
                        _results != null
                            ? 'Nothing found.'
                            : 'This folder is empty.',
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: _layout == _Layout.list
                          ? ListView.builder(
                              itemCount: visible.length,
                              itemBuilder: (context, i) =>
                                  _entryTile(visible[i], visible),
                            )
                          : GridView.builder(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 120,
                                    mainAxisSpacing: 8,
                                    crossAxisSpacing: 8,
                                    childAspectRatio: 0.8,
                                  ),
                              itemCount: visible.length,
                              itemBuilder: (context, i) =>
                                  _entryCell(visible[i], visible),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _tap(DocEntry e, List<DocEntry> visible) {
    if (_selected.isNotEmpty) {
      setState(() {
        if (!_selected.remove(e)) _selected.add(e);
      });
    } else {
      _open(e, visible);
    }
  }

  void _longPress(DocEntry e, List<DocEntry> visible) {
    if (_selected.isNotEmpty) {
      setState(() => _selected.add(e));
    } else {
      unawaited(_itemActions(e, visible));
    }
  }

  Widget _entryTile(DocEntry e, List<DocEntry> visible) {
    final palette = AppPalette.of(context);
    final selected = _selected.contains(e);
    return ListTile(
      selected: selected,
      onTap: () => _tap(e, visible),
      onLongPress: () => _longPress(e, visible),
      leading: GestureDetector(
        onTap: () => setState(() {
          if (!_selected.remove(e)) _selected.add(e);
        }),
        child: selected
            ? const SizedBox.square(
                dimension: 48,
                child: Icon(
                  Icons.check_circle_rounded,
                  semanticLabel: 'Selected',
                ),
              )
            : _DocIcon(entry: e, size: 48),
      ),
      title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          if (!e.isDir) formatBytes(e.size),
          if (e.modified != null) formatDate(e.modified!),
        ].join(' · '),
        style: TextStyle(color: palette.textSecondary),
      ),
      trailing: e.isDir ? const Icon(Icons.chevron_right_rounded) : null,
    );
  }

  Widget _entryCell(DocEntry e, List<DocEntry> visible) {
    final selected = _selected.contains(e);
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '${e.isDir ? 'Folder' : 'File'} ${e.name}',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.thumb),
        onTap: () => _tap(e, visible),
        onLongPress: () => _longPress(e, visible),
        child: Ink(
          decoration: BoxDecoration(
            color: selected ? theme.colorScheme.primaryContainer : null,
            borderRadius: BorderRadius.circular(AppRadius.thumb),
          ),
          child: Column(
            children: [
              Expanded(child: _DocIcon(entry: e, size: 96)),
              Padding(
                padding: const EdgeInsets.all(4),
                child: Text(
                  e.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({required this.path, required this.onTap});

  final List<DocEntry> path;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        reverse: true,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        itemCount: path.length,
        separatorBuilder: (_, _) =>
            const Icon(Icons.chevron_right_rounded, size: 18),
        itemBuilder: (context, r) {
          final i = path.length - 1 - r;
          final last = i == path.length - 1;
          return Center(
            child: TextButton(
              onPressed: last ? null : () => onTap(i),
              child: Text(path[i].name.isEmpty ? 'Folder' : path[i].name),
            ),
          );
        },
      ),
    );
  }
}

class _NomediaBanner extends StatelessWidget {
  const _NomediaBanner();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Material(
        color: palette.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.button),
        child: const Padding(
          padding: EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              Icon(Icons.visibility_off_outlined),
              SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'This folder has a .nomedia file, so galleries and players '
                  "(including MediaPro's library) don't list its media. "
                  'Delete .nomedia to show them.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Type icon, or a thumbnail for images and videos.
class _DocIcon extends ConsumerStatefulWidget {
  const _DocIcon({required this.entry, required this.size});

  final DocEntry entry;
  final double size;

  @override
  ConsumerState<_DocIcon> createState() => _DocIconState();
}

class _DocIconState extends ConsumerState<_DocIcon> {
  static final _cache = <String, Uint8List?>{};
  Future<Uint8List?>? _thumb;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    final kind = e.mediaKind;
    if (e.hasThumb && (kind == MediaKind.image || kind == MediaKind.video)) {
      if (_cache.containsKey(e.uri)) {
        _thumb = Future.value(_cache[e.uri]);
      } else {
        _thumb = ref.read(safFilesProvider).thumbnail(e).then((b) {
          if (_cache.length > 300) _cache.clear();
          return _cache[e.uri] = b;
        });
      }
    }
  }

  IconData get _icon {
    final e = widget.entry;
    if (e.isDir) return Icons.folder_rounded;
    if (e.isZip) return Icons.folder_zip_rounded;
    return switch (e.mediaKind) {
      MediaKind.video => Icons.movie_rounded,
      MediaKind.audio => Icons.music_note_rounded,
      MediaKind.image => Icons.image_rounded,
      null when e.mime == 'application/pdf' => Icons.picture_as_pdf_rounded,
      null when e.mime.startsWith('text/') => Icons.description_rounded,
      null when e.name.toLowerCase().endsWith('.apk') => Icons.android_rounded,
      null => Icons.insert_drive_file_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final icon = Icon(
      _icon,
      size: widget.size * 0.6,
      color: widget.entry.isDir ? palette.warning : palette.textSecondary,
    );
    final thumb = _thumb;
    return SizedBox.square(
      dimension: widget.size,
      child: thumb == null
          ? icon
          : FutureBuilder<Uint8List?>(
              future: thumb,
              builder: (context, snap) => snap.data == null
                  ? icon
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.thumb),
                      child: Image.memory(
                        snap.data!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                    ),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Long-running operations

class OperationResult {
  const OperationResult({
    required this.done,
    required this.skipped,
    required this.failed,
    required this.cancelled,
  });

  final int done;
  final int skipped;
  final int failed;
  final bool cancelled;

  String summary(bool move) {
    final verb = move ? 'Moved' : 'Copied';
    final parts = [
      '$verb $done',
      if (skipped > 0) '$skipped skipped',
      if (failed > 0) "$failed couldn't be ${move ? 'moved' : 'copied'}",
    ];
    return '${parts.join(', ')}${cancelled ? ' (stopped)' : ''}.';
  }
}

/// Runs [run] for each item with a progress dialog and a Cancel button.
/// [run] returns false when the item was skipped.
Future<OperationResult> runFileOperation(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required List<DocEntry> items,
  required Future<bool> Function(DocEntry entry, String opId) run,
}) async {
  final files = ref.read(safFilesProvider);
  final opId = files.newOpId();
  final bytes = ValueNotifier<int>(0);
  final current = ValueNotifier<int>(0);
  var cancelled = false;
  final sub = files.progress.listen((p) {
    if (p.opId == opId) bytes.value = p.bytes;
  });
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(title),
          content: ListenableBuilder(
            listenable: Listenable.merge([bytes, current]),
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  value: items.length > 1 ? current.value / items.length : null,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  [
                    if (items.length > 1)
                      'Item ${current.value + 1} of ${items.length}',
                    '${formatBytes(bytes.value)} processed',
                  ].join(' · '),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                cancelled = true;
                unawaited(files.cancel(opId));
              },
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    ),
  );
  var done = 0;
  var skipped = 0;
  var failed = 0;
  for (var i = 0; i < items.length && !cancelled; i++) {
    current.value = i;
    try {
      if (await run(items[i], opId)) {
        done++;
      } else {
        skipped++;
      }
    } on FileOpException catch (e) {
      if (e.cancelled) {
        cancelled = true;
      } else {
        failed++;
      }
    }
  }
  await sub.cancel();
  await files.finish(opId);
  navigator.pop();
  bytes.dispose();
  current.dispose();
  return OperationResult(
    done: done,
    skipped: skipped,
    failed: failed,
    cancelled: cancelled,
  );
}
