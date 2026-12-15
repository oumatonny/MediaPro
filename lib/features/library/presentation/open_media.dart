import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../player/application/audio_controller.dart';
import '../domain/media_item.dart';

/// Opens [items][index] in the right viewer. [items] may mix kinds (a folder);
/// only items of the tapped kind are used as the playlist / gallery.
void openMedia(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
  int index,
) {
  final tapped = items[index];
  final same = items.where((i) => i.kind == tapped.kind).toList();
  final request = PlaybackRequest(same, same.indexOf(tapped));
  switch (tapped.kind) {
    case MediaKind.video:
      unawaited(context.push(AppRoutes.watch, extra: request));
    case MediaKind.image:
      unawaited(context.push(AppRoutes.photo, extra: request));
    case MediaKind.audio:
      unawaited(
        ref
            .read(audioControllerProvider.notifier)
            .playQueue(request.items, request.index),
      );
  }
}
