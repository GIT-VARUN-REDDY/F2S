import 'package:flutter/material.dart';

import '../../theme/appearance_colors.dart';
import '../pair/chat_sheet.dart' show ChatBubbleAppearance;
import '../../theme/pairzee_theme.dart';

/// Edits a private draft. The app retains its current palette until Save works.
class AppearanceStudio extends StatefulWidget {
  const AppearanceStudio({
    super.key,
    required this.initial,
    required this.initialBrightness,
    required this.onSave,
  });

  final PairzeeAppearance initial;
  final Brightness initialBrightness;
  final Future<bool> Function(PairzeeAppearance) onSave;

  @override
  State<AppearanceStudio> createState() => _AppearanceStudioState();
}

class _AppearanceStudioState extends State<AppearanceStudio> {
  late PairzeeAppearance _draft = widget.initial;
  late Brightness _mode = widget.initialBrightness;
  bool _saving = false;
  bool _saveFailed = false;

  AppearancePalette get _palette => _draft.forBrightness(_mode);

  void _change(AppearancePalette palette) {
    setState(() {
      _draft = _draft.withPalette(_mode, palette);
      _saveFailed = false;
    });
  }

  Future<void> _edit(AppearanceField field) async {
    final result = await Navigator.of(context).push<_ColorResult>(
      MaterialPageRoute(
        builder: (_) => _ColorEditor(
          brightness: _mode,
          palette: _palette,
          field: field,
        ),
      ),
    );
    if (!mounted || result == null) return;
    _change(_palette.withColor(field, result.color));
  }

  void _preset(_StudioPreset preset) {
    final dark = _mode == Brightness.dark;
    _change(_palette
        .withColor(AppearanceField.background, dark ? preset.dark : preset.light)
        .withColor(AppearanceField.accent, preset.accent));
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saveFailed = false;
      _saving = true;
    });
    bool saved = false;
    try {
      saved = await widget.onSave(_draft);
    } catch (_) {
      // Keep the draft so the user can try again.
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saveFailed = !saved;
    });
    if (saved) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final chromeTheme = buildPairzeeTheme(_mode);
    final navigator = Navigator.of(context);
    return Theme(
      data: chromeTheme,
      child: PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar: AppBar(title: const Text('Appearance')),
          body: SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                const Text('Make Pairzee yours'),
                const SizedBox(height: 5),
                const Text(
                  'Light and dark have separate palettes. Nothing changes until you save.',
                ),
                const SizedBox(height: 16),
                SegmentedButton<Brightness>(
                  segments: const [
                    ButtonSegment(
                      value: Brightness.light,
                      icon: Icon(Icons.light_mode_outlined),
                      label: Text('Light'),
                    ),
                    ButtonSegment(
                      value: Brightness.dark,
                      icon: Icon(Icons.dark_mode_outlined),
                      label: Text('Dark'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: _saving
                      ? null
                      : (selection) => setState(() => _mode = selection.single),
                ),
                const SizedBox(height: 16),
                _AppearancePreview(brightness: _mode, palette: _palette),
                const SizedBox(height: 22),
                const _SectionLabel('Tint strength'),
                const SizedBox(height: 4),
                const Text(
                  'At zero, the surfaces stay close to white in Light or black in Dark.',
                ),
                Slider(
                  key: const ValueKey('appearance-tint-strength'),
                  value: _palette.tintStrength.clamp(0.0, 1.0).toDouble(),
                  divisions: 20,
                  label: '${(_palette.tintStrength * 100).round()}%',
                  semanticFormatterCallback: (value) =>
                      '${(value * 100).round()} percent tint strength',
                  onChanged: _saving
                      ? null
                      : (value) =>
                          _change(_palette.copyWith(tintStrength: value)),
                ),
                const SizedBox(height: 4),
                const _SectionLabel('Quick palettes'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final preset in _presets)
                      ActionChip(
                        avatar: _Swatch(color: preset.accent, size: 17),
                        label: Text(preset.name),
                        onPressed: _saving ? null : () => _preset(preset),
                      ),
                    ActionChip(
                      label: const Text('Reset this mode'),
                      onPressed: _saving
                          ? null
                          : () => _change(const AppearancePalette()),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const _SectionLabel('App colors'),
                for (final field in const [
                  AppearanceField.background,
                  AppearanceField.accent,
                  AppearanceField.surface,
                  AppearanceField.text,
                  AppearanceField.textBackground,
                ])
                  _colorRow(field),
                const SizedBox(height: 16),
                const _SectionLabel('Chat colors'),
                const SizedBox(height: 4),
                const Text(
                  'Choose separate colors for messages you send and receive.',
                ),
                for (final field in const [
                  AppearanceField.sentBubble,
                  AppearanceField.sentText,
                  AppearanceField.receivedBubble,
                  AppearanceField.receivedText,
                ])
                  _colorRow(field),
              ],
            ),
          ),
          bottomNavigationBar: _StudioActions(
            cancel: _saving ? null : () => navigator.maybePop(),
            confirm: _saving ? null : _save,
            confirmLabel: _saving ? 'Saving…' : 'Save appearance',
            error: _saveFailed ? 'Couldn’t save. Your draft is still here.' : null,
          ),
        ),
      ),
    );
  }

  Widget _colorRow(AppearanceField field) {
    final color = _palette.colorFor(field);
    return ListTile(
      key: ValueKey('appearance-field-${field.name}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Builder(
        builder: (context) => _Swatch(color: color ?? _fallback(context, field)),
      ),
      title: Text(_label(field)),
      subtitle: Text(color == null ? 'Default' : _hex(color)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: _saving ? null : () => _edit(field),
    );
  }
}

class _StudioActions extends StatelessWidget {
  const _StudioActions({
    required this.cancel,
    required this.confirm,
    required this.confirmLabel,
    this.error,
  });

  final VoidCallback? cancel;
  final VoidCallback? confirm;
  final String confirmLabel;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.surface,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(error!, style: TextStyle(color: c.error)),
                ),
              ),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              overflowSpacing: 4,
              children: [
                TextButton(onPressed: cancel, child: const Text('Cancel')),
                FilledButton(onPressed: confirm, child: Text(confirmLabel)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(label, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _ColorResult {
  const _ColorResult(this.color);
  final Color? color;
}

class _ColorEditor extends StatefulWidget {
  const _ColorEditor({
    required this.brightness,
    required this.palette,
    required this.field,
  });

  final Brightness brightness;
  final AppearancePalette palette;
  final AppearanceField field;

  @override
  State<_ColorEditor> createState() => _ColorEditorState();
}

class _ColorEditorState extends State<_ColorEditor> {
  late Color? _color = widget.palette.colorFor(widget.field);
  late final TextEditingController _hexController = TextEditingController(
    text: _color == null ? '' : _hex(_color!),
  );
  String? _error;

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  void _select(Color? color) {
    _hexController.text = color == null ? '' : _hex(color);
    setState(() {
      _color = color;
      _error = null;
    });
  }

  void _entered(String input) {
    final value = input.trim();
    final color = _parseHex(value);
    setState(() {
      _error = value.isNotEmpty && color == null ? 'Enter a valid hex color.' : null;
      if (_error == null) _color = color;
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.palette.withColor(widget.field, _color);
    return Theme(
      data: buildPairzeeTheme(widget.brightness),
      child: Scaffold(
        appBar: AppBar(title: Text(_label(widget.field))),
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _AppearancePreview(brightness: widget.brightness, palette: draft, editing: widget.field),
              const SizedBox(height: 20),
              const _SectionLabel('Choose a color'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final swatch in _swatches)
                    Tooltip(
                      message: swatch.name,
                      child: Semantics(
                        selected: swatch.color == _color,
                        child: IconButton(
                          key: ValueKey('appearance-swatch-${swatch.name}'),
                          onPressed: () => _select(swatch.color),
                          icon: _Swatch(
                            color: swatch.color,
                            selected: swatch.color == _color,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('appearance-hex'),
                controller: _hexController,
                maxLength: 7,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Hex color',
                  hintText: '#F4BEDE',
                  helperText: '3 or 6 hex digits',
                  errorText: _error,
                  counterText: '',
                ),
                onChanged: _entered,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => _select(null),
                  child: const Text('Use default color'),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: _StudioActions(
          cancel: () => Navigator.of(context).maybePop(),
          confirm: _error != null
              ? null
              : () => Navigator.of(context).pop(_ColorResult(_color)),
          confirmLabel: 'Use color',
        ),
      ),
    );
  }
}

class _AppearancePreview extends StatelessWidget {
  const _AppearancePreview({required this.brightness, required this.palette, this.editing});
  final Brightness brightness;
  final AppearancePalette palette;
  final AppearanceField? editing;

  @override
  Widget build(BuildContext context) => Theme(
    data: buildPairzeeTheme(brightness, appearance: palette),
    child: Builder(builder: _buildPreview),
  );

  Widget _buildPreview(BuildContext context) {
    final c = PairzeeColors.of(context);
    final t = Theme.of(context).textTheme;
    final mainInk = palette.text ?? c.ink;
    final sentStyle = ChatBubbleAppearance.resolve(context, mine: true);
    final receivedStyle = ChatBubbleAppearance.resolve(context, mine: false);
    final sentInk = sentStyle.text;
    final receivedInk = receivedStyle.text;
    final Color? sentFill = sentStyle.fill;
    final Color? receivedFill = receivedStyle.fill;
    final sent = sentFill ?? c.brandGrad.colors.first;
    final received = receivedFill ?? _receivedDefault(c);
    final textBackground = palette.textBackground;
    final previewSurface = c.glassSolid;
    final contrastPairs = [
      (mainInk, textBackground ?? previewSurface),
      (mainInk, textBackground ?? c.bg),
      for (final stop in _contrastSurfaces(sentStyle.gradient, sent))
        (sentInk, stop),
      for (final stop in _contrastSurfaces(receivedStyle.gradient, received))
        (receivedInk, stop),
    ];
    final lowContrast =
        contrastPairs.any((pair) => _contrast(pair.$1, pair.$2) < 4.5);
    final neutral = buildPairzeeTheme(brightness).colorScheme;
    return DecoratedBox(
      key: const ValueKey('appearance-live-preview'),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border.all(color: c.edge),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            editing == null ? 'Live preview' : 'Live preview · ${_label(editing!)}',
            style: t.labelLarge,
          ),
          const SizedBox(height: 8),
          DecoratedBox(
            key: const ValueKey('appearance-preview-surface'),
            decoration: BoxDecoration(
              color: previewSurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: Text(
                    'Your PairSpace',
                    key: const ValueKey('appearance-preview-text'),
                    style: t.titleMedium?.copyWith(
                      color: mainInk,
                      backgroundColor: textBackground,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.favorite_rounded,
                  key: const ValueKey('appearance-preview-accent'),
                  color: palette.accent ?? c.ember,
                ),
              ]),
            ),
          ),
          const SizedBox(height: 9),
          _PreviewBubble(
            label: 'Received',
            content: 'Want to watch something?',
            ink: receivedInk,
            fill: received,
            gradient: receivedStyle.gradient,
            mine: false,
          ),
          const SizedBox(height: 6),
          _PreviewBubble(
            label: 'Sent',
            content: 'Pick a video!',
            ink: sentInk,
            fill: sent,
            gradient: sentStyle.gradient,
            mine: true,
          ),
          if (lowContrast)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: neutral.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.contrast_rounded,
                          size: 16,
                          color: neutral.onSurface,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Some preview text may be hard to read.',
                            style: TextStyle(
                              color: neutral.onSurface,
                              backgroundColor: Colors.transparent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _PreviewBubble extends StatelessWidget {
  const _PreviewBubble({
    required this.label,
    required this.content,
    required this.ink,
    required this.fill,
    required this.mine,
    this.gradient,
  });

  final String label;
  final String content;
  final Color ink;
  final Color fill;
  final bool mine;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) => Align(
    alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
    child: Semantics(
      label: label,
      child: DecoratedBox(
        key: ValueKey('appearance-preview-bubble-$label'),
        decoration: BoxDecoration(
          color: fill,
          gradient: gradient,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Text(content, style: TextStyle(color: ink, backgroundColor: Colors.transparent)),
        ),
      ),
    ),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, this.size = 29, this.selected = false});
  final Color color;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: c.edgeStrong),
      ),
      child: selected
          ? Icon(Icons.check, size: size * .65,
              color: _contrast(Colors.white, color) >= 4.5 ? Colors.white : Colors.black)
          : null,
    );
  }
}

String _label(AppearanceField field) => switch (field) {
  AppearanceField.background => 'App background',
  AppearanceField.accent => 'Accent',
  AppearanceField.surface => 'Cards and surfaces',
  AppearanceField.text => 'App text',
  AppearanceField.textBackground => 'Text background',
  AppearanceField.sentBubble => 'Sent bubble',
  AppearanceField.sentText => 'Sent text',
  AppearanceField.receivedBubble => 'Received bubble',
  AppearanceField.receivedText => 'Received text',
};

Color _fallback(BuildContext context, AppearanceField field) {
  final c = PairzeeColors.of(context);
  return switch (field) {
    AppearanceField.background => c.bg,
    AppearanceField.accent => c.ember,
    AppearanceField.surface => c.glassSolid,
    AppearanceField.text => c.ink,
    AppearanceField.textBackground => c.bg,
    AppearanceField.sentBubble => c.brandGrad.colors.first,
    AppearanceField.sentText => c.onAccent,
    AppearanceField.receivedBubble => _receivedDefault(c),
    AppearanceField.receivedText => c.ink,
  };
}

Color _receivedDefault(PairzeeColors colors) => colors.isDark
    ? const Color(0xFF372441)
    : const Color(0xFFF6E1EF);

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Color? _parseHex(String text) {
  final raw = text.startsWith('#') ? text.substring(1) : text;
  if (!RegExp(r'^(?:[a-fA-F0-9]{3}|[a-fA-F0-9]{6})$').hasMatch(raw)) return null;
  final expanded = raw.length == 3
      ? raw.split('').map((digit) => digit + digit).join()
      : raw;
  return Color(0xFF000000 | int.parse(expanded, radix: 16));
}

Iterable<Color> _contrastSurfaces(Gradient? gradient, Color fill) =>
    gradient is LinearGradient ? gradient.colors : [fill];

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

typedef _StudioPreset = ({String name, Color light, Color dark, Color accent});
const _presets = <_StudioPreset>[
  (name: 'Blush', light: Color(0xFFFFEDF5), dark: Color(0xFF2A1424), accent: Color(0xFFF293BC)),
  (name: 'Lavender', light: Color(0xFFF1ECFF), dark: Color(0xFF221938), accent: Color(0xFFB09AF7)),
  (name: 'Mint', light: Color(0xFFE6F8F1), dark: Color(0xFF0C2524), accent: Color(0xFF87D5BB)),
  (name: 'Peach', light: Color(0xFFFFF0E5), dark: Color(0xFF2C1912), accent: Color(0xFFF3AA85)),
];

const _swatches = <({String name, Color color})>[
  (name: 'Porcelain', color: Color(0xFFFFFAFD)),
  (name: 'Rose', color: Color(0xFFF293BC)),
  (name: 'Lavender', color: Color(0xFFB09AF7)),
  (name: 'Ink', color: Color(0xFF170F20)),
  (name: 'Plum', color: Color(0xFF4B2853)),
  (name: 'Blush', color: Color(0xFFFFD9E6)),
  (name: 'Mint', color: Color(0xFF87D5BB)),
  (name: 'Peach', color: Color(0xFFF3AA85)),
];
