import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PairPill {
  voice('Voice call', Icons.call_rounded),
  video('Video call', Icons.videocam_rounded),
  chat('Chat', Icons.chat_bubble_rounded),
  games('Games', Icons.sports_esports_outlined, 0),
  draw('Draw', Icons.brush_outlined, 2),
  watch('Watch', Icons.play_circle_outline_rounded, 3);

  const PairPill(this.label, this.icon, [this.tab]);
  final String label;
  final IconData icon;
  final int? tab;
}

class PairPillTint {
  const PairPillTint({this.background, this.label});
  final Color? background;
  final Color? label;

  Color readableLabel(Color defaultLabel, {Color? defaultBackground}) {
    final fill = background ?? defaultBackground;
    final ink = label ?? defaultLabel;
    if (fill == null) return defaultLabel;
    final a = ink.computeLuminance();
    final b = fill.computeLuminance();
    final ratio = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    if (ratio >= 4.5) return ink;
    return b > .179 ? Colors.black : Colors.white;
  }

  Map<String, Object?> toJson() => {
    'background': background?.toARGB32(),
    'label': label?.toARGB32(),
  };

  factory PairPillTint.fromJson(Object? value) {
    Color? color(Object? value) => value is int && value >= 0 &&
        value <= 0xffffffff ? Color(0xff000000 | (value & 0xffffff)) : null;
    return value is Map
        ? PairPillTint(
            background: color(value['background']),
            label: color(value['label']),
          )
        : const PairPillTint();
  }
}

class PairPillPalette {
  const PairPillPalette._(this.actions, this.activities, this.tints);

  static const defaultActions = [PairPill.voice, PairPill.video, PairPill.chat];
  static const defaultActivities = [PairPill.games, PairPill.draw, PairPill.watch];
  static const defaults = PairPillPalette._(defaultActions, defaultActivities, {});

  final List<PairPill> actions;
  final List<PairPill> activities;
  final Map<PairPill, PairPillTint> tints;

  PairPillTint of(PairPill pill) => tints[pill] ?? const PairPillTint();

  PairPillPalette withTint(PairPill pill, PairPillTint tint) =>
      PairPillPalette._(actions, activities, Map.unmodifiable({...tints, pill: tint}));

  // Accept Flutter ReorderableListView's insertion index.
  PairPillPalette reorder({required bool forActions, required int oldIndex,
      required int newIndex}) {
    final order = [...(forActions ? actions : activities)];
    if (newIndex > oldIndex) newIndex--;
    if (oldIndex == newIndex) return this;
    order.insert(newIndex, order.removeAt(oldIndex));
    final result = List<PairPill>.unmodifiable(order);
    return PairPillPalette._(
      forActions ? result : actions,
      forActions ? activities : result,
      tints,
    );
  }

  Map<String, Object?> toJson() => {
    'actions': actions.map((item) => item.name).toList(),
    'activities': activities.map((item) => item.name).toList(),
    'tints': tints.map((item, tint) => MapEntry(item.name, tint.toJson())),
  };

  factory PairPillPalette.fromJson(Object? data) {
    if (data is! Map) return defaults;
    List<PairPill> order(Object? raw, List<PairPill> defaults) {
      final output = <PairPill>{};
      if (raw is List) {
        for (final id in raw) {
          output.addAll(defaults.where((item) => item.name == id));
        }
      }
      return List.unmodifiable(output..addAll(defaults));
    }
    final tints = data['tints'];
    return PairPillPalette._(order(data['actions'], defaultActions),
      order(data['activities'], defaultActivities),
      Map.unmodifiable({
        if (tints is Map)
          for (final item in PairPill.values)
            if (tints.containsKey(item.name))
              item: PairPillTint.fromJson(tints[item.name]),
      }),
    );
  }
}

class PairPillSettings {
  const PairPillSettings({
    this.light = PairPillPalette.defaults,
    this.dark = PairPillPalette.defaults,
  });
  final PairPillPalette light;
  final PairPillPalette dark;

  PairPillPalette forTheme(Brightness brightness) =>
      brightness == Brightness.light ? light : dark;

  PairPillSettings change(Brightness brightness, PairPillPalette palette) =>
      brightness == Brightness.light
          ? PairPillSettings(light: palette, dark: dark)
          : PairPillSettings(light: light, dark: palette);
}

class PairPillPreferences extends ChangeNotifier {
  static final instance = PairPillPreferences();
  static const _key = 'pairspace_pill_studio_v1';

  PairPillSettings current = const PairPillSettings();
  Future<void>? _loading;

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final encoded = (await SharedPreferences.getInstance()).getString(_key);
      final decoded = encoded == null ? null : jsonDecode(encoded);
      if (decoded is Map) {
        current = PairPillSettings(
          light: PairPillPalette.fromJson(decoded['light']),
          dark: PairPillPalette.fromJson(decoded['dark']),
        );
        notifyListeners();
      }
    } on Exception {
      // Unavailable/corrupt local settings must not block PairSpace.
    }
  }

  Future<bool> save(PairPillSettings settings) async {
    await ensureLoaded();
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString(_key, jsonEncode({
        'light': settings.light.toJson(),
        'dark': settings.dark.toJson(),
      }));
      if (saved) {
        current = settings;
        notifyListeners();
      }
      return saved;
    } on Exception {
      return false;
    }
  }
}
