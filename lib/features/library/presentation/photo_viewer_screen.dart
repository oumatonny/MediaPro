import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/media_source.dart';
import '../domain/media_item.dart';

/// Full-screen photo browser: swipe between photos, pinch to zoom.
class PhotoViewerScreen extends ConsumerStatefulWidget {
  const PhotoViewerScreen({super.key, required this.request});

  final PlaybackRequest request;

  @override
  ConsumerState<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends ConsumerState<PhotoViewerScreen> {
  late final _pages = PageController(initialPage: widget.request.index);
  late int _index = widget.request.index;
  bool _chrome = true;
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _showDetails(MediaItem item) {
    final rows = [
      ('Name', item.name),
      ('Folder', item.folder.isEmpty ? 'Storage root' : item.folder),
      if (item.width > 0) ('Resolution', '${item.width} × ${item.height}'),
      ('Size', formatBytes(item.size)),
      ('Added', formatDate(item.dateAdded)),
      if (item.mimeType != null) ('Type', item.mimeType!),
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.request.items;
    final item = items[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: _chrome
          ? AppBar(
              backgroundColor: Colors.black.withValues(alpha: 0.5),
              foregroundColor: Colors.white,
              title: Text(
                '${_index + 1} of ${items.length}',
                style: const TextStyle(color: Colors.white),
              ),
              actions: [
                IconButton(
                  tooltip: 'Details',
                  onPressed: () => _showDetails(item),
                  icon: const Icon(Icons.info_outline_rounded),
                ),
              ],
            )
          : null,
      body: GestureDetector(
        onTap: () => setState(() => _chrome = !_chrome),
        child: PageView.builder(
          controller: _pages,
          physics: _zoomed
              ? const NeverScrollableScrollPhysics()
              : const PageScrollPhysics(),
          itemCount: items.length,
          onPageChanged: (i) => setState(() {
            _index = i;
            _zoomed = false;
          }),
          itemBuilder: (context, i) => _ZoomablePhoto(
            item: items[i],
            onZoomChanged: (z) {
              if (z != _zoomed) setState(() => _zoomed = z);
            },
          ),
        ),
      ),
    );
  }
}

class _ZoomablePhoto extends ConsumerStatefulWidget {
  const _ZoomablePhoto({required this.item, required this.onZoomChanged});

  final MediaItem item;
  final ValueChanged<bool> onZoomChanged;

  @override
  ConsumerState<_ZoomablePhoto> createState() => _ZoomablePhotoState();
}

class _ZoomablePhotoState extends ConsumerState<_ZoomablePhoto> {
  final _transform = TransformationController();
  late final Future<Uint8List?> _bytes = ref
      .read(mediaSourceProvider)
      .image(widget.item, 2560);

  @override
  void initState() {
    super.initState();
    _transform.addListener(() {
      widget.onZoomChanged(_transform.value.getMaxScaleOnAxis() > 1.01);
    });
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white),
          );
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                "This photo can't be opened. It may have been moved or "
                'deleted, or use an unsupported format.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70),
              ),
            ),
          );
        }
        return InteractiveViewer(
          transformationController: _transform,
          maxScale: 6,
          child: Center(
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              semanticLabel: widget.item.name,
            ),
          ),
        );
      },
    );
  }
}
