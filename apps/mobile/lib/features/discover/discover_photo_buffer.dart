import 'dart:async';

import 'package:flutter/widgets.dart';

/// Keeps a small rolling window of identically-sized images live in Flutter's
/// decoder cache. The card uses the exact same provider as this buffer.
class DiscoverPhotoBuffer {
  DiscoverPhotoBuffer({this.maxLoads = 3});

  static const lookAhead = 5;
  final int maxLoads;
  final _entries = <ImageProvider, _BufferedPhoto>{};
  List<ImageProvider> _wanted = const [];
  ImageConfiguration _configuration = ImageConfiguration.empty;
  bool _scheduled = false;
  bool _disposed = false;

  void warm(List<ImageProvider> ordered, ImageConfiguration configuration) {
    if (_disposed) return;
    _wanted = ordered.toSet().toList(growable: false);
    _configuration = configuration;
    final next = _wanted.toSet();
    _entries.removeWhere((provider, entry) {
      if (next.contains(provider)) return false;
      entry.release();
      return true;
    });
    _schedule();
  }

  void _schedule() {
    if (_disposed || _scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (_disposed) return;
      var loading = _entries.values.where((entry) => !entry.finished).length;
      for (final provider in _wanted) {
        if (loading >= maxLoads) break;
        if (_entries.containsKey(provider)) continue;
        final stream = provider.resolve(_configuration);
        late final _BufferedPhoto entry;
        final listener = ImageStreamListener(
          (image, _) {
            image.dispose();
            if (!entry.finished) {
              entry.finished = true;
              _schedule();
            }
          },
          onError: (Object _, StackTrace? __) {
            entry.finished = true;
            _schedule();
          },
        );
        entry = _BufferedPhoto(stream, listener);
        _entries[provider] = entry;
        stream.addListener(listener);
        if (!entry.finished) loading++;
      }
    });
  }

  void dispose() {
    _disposed = true;
    for (final entry in _entries.values) {
      entry.release();
    }
    _entries.clear();
    _wanted = const [];
  }
}

class _BufferedPhoto {
  _BufferedPhoto(this.stream, this.listener);
  final ImageStream stream;
  final ImageStreamListener listener;
  bool finished = false;

  void release() => stream.removeListener(listener);
}

ImageProvider discoverPhotoProvider(String url, int decodeWidth) => ResizeImage(
      NetworkImage(url),
      width: decodeWidth.clamp(32, 840),
      height: 1120,
      policy: ResizeImagePolicy.fit,
    );
