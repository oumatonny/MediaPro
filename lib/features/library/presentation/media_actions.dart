import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/platform/platform_service.dart';
import '../../../core/storage/user_data.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../player/application/audio_controller.dart';
import '../../vault/presentation/vault_session.dart';
import '../application/media_library.dart';
import '../data/media_source.dart';
import '../domain/media_item.dart';
import 'open_media.dart';

/// Long-press actions for a library item.
Future<void> showMediaActions(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> list,
  int index,
) async {
  final item = list[index];
  final user = ref.read(userDataProvider.notifier);
  final isAudio = item.kind == MediaKind.audio;
  final favourite = ref.read(userDataProvider).favourites.contains(item.uri);
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                item.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(item.folder.isEmpty ? item.name : item.folder),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.play_arrow_rounded),
              title: Text(item.kind == MediaKind.image ? 'Open' : 'Play'),
              onTap: () => Navigator.pop(context, 'open'),
            ),
            if (isAudio) ...[
              ListTile(
                leading: Icon(
                  favourite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                ),
                title: Text(
                  favourite ? 'Remove from favourites' : 'Add to favourites',
                ),
                onTap: () => Navigator.pop(context, 'fav'),
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded),
                title: const Text('Add to playlist'),
                onTap: () => Navigator.pop(context, 'playlist'),
              ),
            ],
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('Share'),
              onTap: () => Navigator.pop(context, 'share'),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Details'),
              onTap: () => Navigator.pop(context, 'details'),
            ),
            ListTile(
              leading: const Icon(Icons.lock_outline_rounded),
              title: const Text('Move to Private Vault'),
              subtitle: const Text(
                'Encrypts a copy, then offers to delete '
                'the original',
              ),
              onTap: () => Navigator.pop(context, 'vault'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Delete from phone'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'open':
      openMedia(context, ref, list, index);
    case 'fav':
      user.toggleFavourite(item.uri);
    case 'playlist':
      await addToPlaylist(context, ref, [item.uri]);
    case 'share':
      await ref.read(platformServiceProvider).share([
        item.uri,
      ], item.mimeType ?? '*/*');
    case 'details':
      await showMediaDetails(context, item);
    case 'vault':
      ref.read(pendingVaultImportProvider.notifier).set([item]);
      ref.read(vaultSessionProvider.notifier).lock();
      context.go(AppRoutes.vault);
      showAppSnackBar(
        context,
        'Unlock the vault to move "${item.displayTitle}" into it.',
      );
    case 'delete':
      await deleteMedia(context, ref, [item]);
  }
}

/// Deletes library items through Android's confirmation dialog.
Future<void> deleteMedia(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
) async {
  try {
    final ok = await ref.read(mediaSourceProvider).delete(items);
    if (ok) {
      ref.invalidate(mediaLibraryProvider);
      if (context.mounted) {
        showAppSnackBar(
          context,
          'Deleted ${items.length} file${items.length == 1 ? '' : 's'}.',
        );
      }
    }
  } on PlatformException {
    if (context.mounted) {
      showAppSnackBar(
        context,
        'Deleting from the library needs Android 11 or newer. Use Files → '
        'Device → Open a folder to manage files on this phone.',
      );
    }
  }
}

Future<void> showMediaDetails(BuildContext context, MediaItem item) {
  final rows = [
    ('Name', item.name),
    if (item.title != null) ('Title', item.title!),
    if (item.artist != null) ('Artist', item.artist!),
    if (item.album != null) ('Album', item.album!),
    ('Folder', item.folder.isEmpty ? 'Storage root' : item.folder),
    ('Storage', item.isOnSdCard ? 'SD card' : 'Internal storage'),
    if (item.width > 0) ('Resolution', '${item.width} × ${item.height}'),
    if (item.duration > Duration.zero)
      ('Length', formatDuration(item.duration)),
    ('Size', formatBytes(item.size)),
    ('Added', formatDate(item.dateAdded)),
    if (item.mimeType != null) ('Type', item.mimeType!),
  ];
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, value) in rows)
              ListTile(
                dense: true,
                title: Text(label),
                subtitle: SelectableText(value),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Lets the user pick (or create) a playlist and adds [uris] to it.
Future<void> addToPlaylist(
  BuildContext context,
  WidgetRef ref,
  List<String> uris,
) async {
  final playlists = ref.read(userDataProvider).playlists;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.add_rounded),
            title: const Text('New playlist'),
            onTap: () => Navigator.pop(context, ''),
          ),
          for (final p in playlists)
            ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: Text(p.name),
              subtitle: Text('${p.uris.length} songs'),
              onTap: () => Navigator.pop(context, p.id),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  final user = ref.read(userDataProvider.notifier);
  if (choice.isEmpty) {
    final name = await askName(context, title: 'New playlist');
    if (name == null) return;
    user.createPlaylist(name, uris);
  } else {
    user.addToPlaylist(choice, uris);
  }
  if (context.mounted) showAppSnackBar(context, 'Added to playlist.');
}

/// Text prompt for names. Null when cancelled or empty.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
  String label = 'Name',
  String action = 'Save',
  TextInputType? keyboard,
}) => showTextPrompt(
  context,
  title: title,
  initial: initial,
  label: label,
  action: action,
  keyboard: keyboard,
);

/// Plays [items] as a new music queue.
void playAll(WidgetRef ref, List<MediaItem> items, {int index = 0}) {
  if (items.isEmpty) return;
  unawaited(ref.read(audioControllerProvider.notifier).playQueue(items, index));
}
