import 'dart:convert';

import 'package:flutter/material.dart';

enum AppearanceField {
  background,
  accent,
  surface,
  text,
  textBackground,
  sentBubble,
  sentText,
  receivedBubble,
  receivedText,
}

@immutable
class AppearancePalette extends ThemeExtension<AppearancePalette> {
  const AppearancePalette({
    this.tintStrength = 1,
    this.background,
    this.accent,
    this.surface,
    this.text,
    this.textBackground,
    this.sentBubble,
    this.sentText,
    this.receivedBubble,
    this.receivedText,
  });

  final double tintStrength;
  final Color? background, accent, surface, text, textBackground;
  final Color? sentBubble, sentText, receivedBubble, receivedText;

  Color? colorFor(AppearanceField field) => switch (field) {
    AppearanceField.background => background,
    AppearanceField.accent => accent,
    AppearanceField.surface => surface,
    AppearanceField.text => text,
    AppearanceField.textBackground => textBackground,
    AppearanceField.sentBubble => sentBubble,
    AppearanceField.sentText => sentText,
    AppearanceField.receivedBubble => receivedBubble,
    AppearanceField.receivedText => receivedText,
  };

  AppearancePalette withColor(AppearanceField field, Color? color) =>
      _from(tintStrength, (key) => key == field ? color : colorFor(key));

  @override
  AppearancePalette copyWith({
    double? tintStrength,
    Color? background,
    Color? accent,
    Color? surface,
    Color? text,
    Color? textBackground,
    Color? sentBubble,
    Color? sentText,
    Color? receivedBubble,
    Color? receivedText,
  }) => AppearancePalette(
    tintStrength: (tintStrength ?? this.tintStrength).clamp(0.0, 1.0).toDouble(),
    background: background ?? this.background,
    accent: accent ?? this.accent,
    surface: surface ?? this.surface,
    text: text ?? this.text,
    textBackground: textBackground ?? this.textBackground,
    sentBubble: sentBubble ?? this.sentBubble,
    sentText: sentText ?? this.sentText,
    receivedBubble: receivedBubble ?? this.receivedBubble,
    receivedText: receivedText ?? this.receivedText,
  );

  static AppearancePalette _from(double tint, Color? Function(AppearanceField) pick) =>
      AppearancePalette(
        tintStrength: tint,
        background: pick(AppearanceField.background),
        accent: pick(AppearanceField.accent),
        surface: pick(AppearanceField.surface),
        text: pick(AppearanceField.text),
        textBackground: pick(AppearanceField.textBackground),
        sentBubble: pick(AppearanceField.sentBubble),
        sentText: pick(AppearanceField.sentText),
        receivedBubble: pick(AppearanceField.receivedBubble),
        receivedText: pick(AppearanceField.receivedText),
      );

  @override
  AppearancePalette lerp(covariant AppearancePalette? other, double t) =>
      other == null ? this : _from(
        tintStrength + (other.tintStrength - tintStrength) * t,
        (field) => Color.lerp(colorFor(field), other.colorFor(field), t),
      );

  Map<String, Object?> toJson() => {
    'strength': tintStrength,
    for (final field in AppearanceField.values)
      if (colorFor(field) case final color?) field.name: color.toARGB32(),
  };

  factory AppearancePalette.fromJson(Object? json) {
    if (json is! Map) return const AppearancePalette();
    final raw = json['strength'];
    final t = raw is num && raw.isFinite ? raw.clamp(0, 1).toDouble() : 1.0;
    return _from(t, (field) {
      final value = json[field.name];
      return value is int && value >= 0 && value <= 0xffffffff
          ? Color(value).withAlpha(255) : null;
    });
  }

  @override
  bool operator ==(Object other) =>
      other is AppearancePalette && tintStrength == other.tintStrength &&
      AppearanceField.values.every((field) => colorFor(field) == other.colorFor(field));

  @override
  int get hashCode => Object.hash(tintStrength,
      Object.hashAll(AppearanceField.values.map(colorFor)));
}

@immutable
class PairzeeAppearance {
  const PairzeeAppearance({
    this.light = const AppearancePalette(),
    this.dark = const AppearancePalette(),
  });

  static const preferenceKey = 'pairzee.appearance_v1';
  final AppearancePalette light, dark;

  AppearancePalette forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  PairzeeAppearance withPalette(Brightness brightness, AppearancePalette palette) =>
      brightness == Brightness.dark
          ? PairzeeAppearance(light: light, dark: palette)
          : PairzeeAppearance(light: palette, dark: dark);

  String encode() => jsonEncode({'light': light.toJson(), 'dark': dark.toJson()});

  factory PairzeeAppearance.decode(String? source) {
    if (source == null || source.isEmpty) return const PairzeeAppearance();
    try {
      final object = jsonDecode(source);
      if (object is Map) {
        return PairzeeAppearance(
          light: AppearancePalette.fromJson(object['light']),
          dark: AppearancePalette.fromJson(object['dark']),
        );
      }
    } on FormatException {
      // Broken preferences must not prevent the app from opening.
    }
    return const PairzeeAppearance();
  }

  @override
  bool operator ==(Object other) =>
      other is PairzeeAppearance && light == other.light && dark == other.dark;
  @override
  int get hashCode => Object.hash(light, dark);
}
