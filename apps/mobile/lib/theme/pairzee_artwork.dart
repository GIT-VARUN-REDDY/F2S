import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'pairzee_theme.dart';

/// Recolor only lavender/purple design elements in bundled decorations.
/// Natural skin tones, other colors, profile photos and live media are retained.
Uint8List neutralizeLavenderRgba((Uint8List, bool) input) {
  final (pixels, dark) = input;
  double ramp(double lo, double hi, double v) {
    final t = ((v - lo) / (hi - lo)).clamp(0.0, 1.0).toDouble();
    return t * t * (3 - 2 * t);
  }
  for (var i = 0; i < pixels.length; i += 4) {
    final alpha = pixels[i + 3];
    if (alpha == 0) continue;
    // Flutter's raw RGBA is premultiplied; unassociate for hue selection.
    final r = pixels[i] / alpha, g = pixels[i + 1] / alpha, b = pixels[i + 2] / alpha;
    final hi = math.max(r, math.max(g, b));
    final lo = math.min(r, math.min(g, b));
    final delta = hi - lo;
    if (delta < .008 || hi == 0) continue;
    double hue;
    if (hi == r) {
      hue = (g - b) / delta;
    } else if (hi == g) {
      hue = (b - r) / delta + 2;
    } else {
      hue = (r - g) / delta + 4;
    }
    hue = (hue * 60 + 360) % 360;
    // Keep true blues, greens, reds, pinks, browns and warm skin untouched.
    final mask = ramp(242, 255, hue) * (1 - ramp(302, 317, hue))
        * ramp(.035, .13, delta / hi);
    if (mask == 0) continue;
    final luma = .2126 * r + .7152 * g + .0722 * b;
    // Neutral materials retain their original shading and specular detail.
    final neutral = dark ? .045 + .49 * luma * luma * luma
        : .52 + .48 * luma;
    for (var channel = 0; channel < 3; channel++) {
      pixels[i + channel] = (pixels[i + channel] * (1 - mask)
          + neutral * alpha * mask).round().clamp(0, alpha).toInt();
    }
  }
  return pixels;
}

class _LavenderAssetKey extends AssetBundleImageKey {
  const _LavenderAssetKey({
    required super.bundle, required super.name, required super.scale,
    required this.dark,
  });
  final bool dark;
  @override
  bool operator ==(Object other) => other is _LavenderAssetKey &&
      other.bundle == bundle && other.name == name && other.scale == scale &&
      other.dark == dark;
  @override
  int get hashCode => Object.hash(bundle, name, scale, dark);
}

/// The original asset remains untouched. Decoded, themed images are cached by
/// asset/scale/brightness. Pixel work is done off the UI isolate.
class _LavenderAsset extends AssetImage {
  const _LavenderAsset(super.assetName, {required this.dark, super.bundle, super.package});
  final bool dark;

  @override
  Future<AssetBundleImageKey> obtainKey(ImageConfiguration configuration) async {
    final key = await super.obtainKey(configuration);
    return _LavenderAssetKey(bundle: key.bundle, name: key.name, scale: key.scale, dark: dark);
  }

  @override
  ImageStreamCompleter loadImage(AssetBundleImageKey key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_load(key as _LavenderAssetKey));

  Future<ImageInfo> _load(_LavenderAssetKey key) async {
    final data = await key.bundle.load(key.name);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final frame = await codec.getNextFrame();
    codec.dispose();
    final original = frame.image;
    try {
      final rgba = await original.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgba == null) return ImageInfo(image: original.clone(), scale: key.scale);
      final pixels = await compute(neutralizeLavenderRgba,
          (rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes), key.dark),
          debugLabel: 'pairzee-art-hue');
      final image = Completer<ui.Image>();
      ui.decodeImageFromPixels(pixels, original.width, original.height,
          ui.PixelFormat.rgba8888, image.complete);
      return ImageInfo(image: await image.future, scale: key.scale);
    } finally {
      original.dispose();
    }
  }

  @override
  bool operator ==(Object other) => other is _LavenderAsset && dark == other.dark &&
      super == other;
  @override
  int get hashCode => Object.hash(super.hashCode, dark);
}

class PairzeeNeutralArt extends StatelessWidget {
  const PairzeeNeutralArt({super.key, required this.child});
  final Image child;
  @override
  Widget build(BuildContext context) {
    final provider = child.image;
    if (provider is! AssetImage) return child;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image(
      key: child.key,
      image: _LavenderAsset(provider.assetName, dark: dark, bundle: provider.bundle, package: provider.package),
      width: child.width, height: child.height, fit: child.fit,
      alignment: child.alignment, repeat: child.repeat, centerSlice: child.centerSlice,
      color: child.color, colorBlendMode: child.colorBlendMode,
      filterQuality: child.filterQuality, isAntiAlias: child.isAntiAlias,
      matchTextDirection: child.matchTextDirection, gaplessPlayback: true,
      excludeFromSemantics: child.excludeFromSemantics, semanticLabel: child.semanticLabel,
      frameBuilder: child.frameBuilder, loadingBuilder: child.loadingBuilder,
      errorBuilder: child.errorBuilder,
    );
  }
}

/// Decorative bundled art. Labels and interactions belong to the caller.
class PairzeeArtwork extends StatelessWidget {
  const PairzeeArtwork({
    super.key,
    required this.asset,
    required this.height,
    required this.fallback,
    this.radius = 16,
    this.alignment = Alignment.center,
    this.maxWidth = double.infinity,
  });

  final String asset;
  final double height, radius, maxWidth;
  final IconData fallback;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: PairzeeNeutralArt(child: Image.asset(
              asset,
              fit: BoxFit.cover,
              alignment: alignment,
              excludeFromSemantics: true,
              errorBuilder: (_, error, stackTrace) => DecoratedBox(
                decoration: BoxDecoration(gradient: colors.activePillGrad),
                child: Icon(fallback, color: colors.activePillInk),
              ),
            )),
          ),
        ),
      ),
    );
  }
}
