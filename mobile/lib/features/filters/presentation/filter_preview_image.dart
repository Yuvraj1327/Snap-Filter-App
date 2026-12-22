import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/preview_image_providers.dart';

/// The picture of a filter in a list: a realistic human preview. It is only a thumbnail, never the effect itself.
///
/// * A bundled filter's picture comes from the app (no I/O beyond the asset).
/// * A downloaded filter's picture is fetched once, kept on disk and read from there afterwards (also offline), and never delays the
///   screen: [placeholder] is shown until it is there, and stays when there is no picture or it cannot be loaded.
class FilterPreviewImage extends ConsumerStatefulWidget {
  const FilterPreviewImage({
    super.key,
    required this.placeholder,
    this.asset,
    this.url,
    this.cacheWidth = 400,
    this.fit = BoxFit.cover,
  });

  final String? asset;
  final String? url;
  final Widget placeholder;

  /// Decode at display size, not full resolution.
  final int cacheWidth;
  final BoxFit fit;

  @override
  ConsumerState<FilterPreviewImage> createState() => _FilterPreviewImageState();
}

class _FilterPreviewImageState extends ConsumerState<FilterPreviewImage> {
  Future<File?>? _file;
  String? _forUrl;

  Future<File?>? _fileFor(String url) {
    if (_forUrl != url) {
      _forUrl = url;
      _file = ref.read(previewImageStoreProvider).resolve(url);
    }
    return _file;
  }

  Widget _image(File file) => Image.file(
        file,
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: widget.cacheWidth,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => widget.placeholder,
      );

  @override
  Widget build(BuildContext context) {
    final asset = widget.asset;
    if (asset != null) {
      return Image.asset(
        asset,
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: widget.cacheWidth,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => widget.placeholder,
      );
    }
    final url = widget.url;
    if (url == null) return widget.placeholder;
    final known = ref.read(previewImageStoreProvider).cached(url);
    if (known != null) return _image(known);
    return FutureBuilder<File?>(
      future: _fileFor(url),
      builder: (context, snapshot) {
        final file = snapshot.data;
        return file == null ? widget.placeholder : _image(file);
      },
    );
  }
}
