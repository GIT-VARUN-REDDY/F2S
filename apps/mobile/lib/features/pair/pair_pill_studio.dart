import 'package:flutter/material.dart';
import '../../theme/pairzee_theme.dart';
import 'pair_pill_preferences.dart';
import 'pair_space_screen.dart';
import 'pair_surface.dart';

class PairPillStudio extends StatefulWidget {
  const PairPillStudio({super.key, this.preferences});
  final PairPillPreferences? preferences;

  @override
  State<PairPillStudio> createState() => _PairPillStudioState();
}

class _PairPillStudioState extends State<PairPillStudio> {
  late final _preferences = widget.preferences ?? PairPillPreferences.instance;
  PairPillSettings? _draft;
  Brightness? _brightness;
  PairPill _active = PairPill.voice;
  int _previewTab = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _preferences.ensureLoaded().then((_) {
      if (mounted) setState(() => _draft = _preferences.current);
    });
  }

  Brightness get _mode => _brightness ?? Theme.of(context).brightness;
  PairPillPalette get _palette => _draft!.forTheme(_mode);

  void _update(PairPillPalette palette) {
    setState(() => _draft = _draft!.change(_mode, palette));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final saved = await _preferences.save(_draft!);
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save your pills. Try again.')),
      );
    }
  }

  void _setColor({required bool isLabel, required Color? color}) {
    final tint = _palette.of(_active);
    _update(_palette.withTint(_active,
      PairPillTint(background: isLabel ? tint.background : color,
        label: isLabel ? color : tint.label)));
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return Scaffold(
      appBar: AppBar(
        title: const Text('PairSpace pills'),
        leading: IconButton(
          tooltip: 'Cancel changes',
          onPressed: _saving ? null : () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close_rounded),
        ),
      ),
      bottomNavigationBar: draft == null ? null : SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Row(children: [
          Expanded(child: OutlinedButton(
            onPressed: _saving ? null : () => Navigator.of(context).maybePop(),
            child: const Text('Cancel'),
          )),
          const SizedBox(width: 12),
          Expanded(child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save'),
          )),
        ]),
      ),
      body: draft == null ? const Center(child: CircularProgressIndicator()) :
        IgnorePointer(
          ignoring: _saving,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text('Customize your pills',
                style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              const Text('Tap a pill to edit it. Drag the handles to move pills within a row. Changes only apply after Save.'),
              const SizedBox(height: 16),
              SegmentedButton<Brightness>(
                segments: const [
                  ButtonSegment(value: Brightness.light, label: Text('Light'),
                    icon: Icon(Icons.light_mode_outlined)),
                  ButtonSegment(value: Brightness.dark, label: Text('Dark'),
                    icon: Icon(Icons.dark_mode_outlined)),
                ],
                selected: {_mode},
                onSelectionChanged: (selected) =>
                    setState(() => _brightness = selected.single),
              ),
              const SizedBox(height: 14),
              Text('Live preview', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              _preview(context),
              const SizedBox(height: 16),
              _editGroup('Actions', _palette.actions, forActions: true),
              const SizedBox(height: 10),
              _editGroup('Activities', _palette.activities, forActions: false),
              const Divider(height: 32),
              Text('Edit ${_active.label}', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              _ColorEdit(label: 'Background color', selected: _palette.of(_active).background,
                onChanged: (value) => _setColor(isLabel: false, color: value)),
              const SizedBox(height: 4),
              _ColorEdit(label: 'Label color', selected: _palette.of(_active).label,
                onChanged: (value) => _setColor(isLabel: true, color: value)),
              const SizedBox(height: 4),
              const Text('If two colors are too close, the preview uses readable black or white text.'),
              const SizedBox(height: 12),
              Align(alignment: AlignmentDirectional.centerStart, child: TextButton(
                onPressed: () => _update(PairPillPalette.defaults),
                child: Text('Reset ${_mode == Brightness.light ? 'light' : 'dark'} pills to defaults'),
              )),
            ],
          ),
        ),
    );
  }

  Widget _preview(BuildContext context) {
    final dark = _mode == Brightness.dark;
    return Theme(
      data: buildPairzeeTheme(_mode),
      child: Builder(builder: (context) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: dark ? const Color(0xff181219) : const Color(0xfffff8fa),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(children: [
              Row(children: [
                for (final (index, pill) in _palette.actions.indexed) ...[
                  if (index > 0) const SizedBox(width: 6),
                  Expanded(child: PairCanvasAction(
                    icon: pill.icon, label: pill.label,
                    primary: pill == PairPill.chat,
                    tint: _palette.of(pill),
                    onTap: () => setState(() => _active = pill),
                  )),
                ],
              ]),
              const SizedBox(height: 8),
              PairActivityTabs(selected: _previewTab, palette: _palette,
                onSelected: (id) => setState(() {
                  _previewTab = id;
                  _active = _palette.activities.firstWhere((pill) => pill.tab == id);
                })),
            ]),
          ),
        );
      }),
    );
  }

  Widget _editGroup(String label, List<PairPill> items, {required bool forActions}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 5),
      LayoutBuilder(builder: (context, constraints) {
        final width = ((constraints.maxWidth - 12) / 3).clamp(88.0, 160.0).toDouble();
        return SizedBox(height: 102, child: ReorderableListView(
          key: ValueKey(label),
          scrollDirection: Axis.horizontal,
          buildDefaultDragHandles: false,
          proxyDecorator: (child, index, animation) => Material(
            elevation: 0, color: Colors.transparent, child: child),
          onReorderItem: (oldIndex, newIndex) => _update(_palette.reorder(
            forActions: forActions, oldIndex: oldIndex,
            newIndex: newIndex > oldIndex ? newIndex + 1 : newIndex)),
          children: [
            for (final (index, pill) in items.indexed)
              SizedBox(key: ValueKey(pill), width: width + 4, child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 4),
                child: Column(children: [
                  Expanded(child: SizedBox(width: double.infinity, child: TextButton(
                    style: TextButton.styleFrom(padding: const EdgeInsets.all(2),
                      backgroundColor: pill == _active ?
                        Theme.of(context).colorScheme.secondaryContainer : null),
                    onPressed: () => setState(() => _active = pill),
                    child: Text(pill.label, textAlign: TextAlign.center),
                  ))),
                  ReorderableDragStartListener(
                    key: ValueKey('drag-${pill.name}'),
                    index: index,
                    child: Semantics(label: 'Drag ${pill.label}', child: const SizedBox(
                      height: 48, width: 48, child: Icon(Icons.drag_indicator_rounded, size: 21),
                    )),
                  ),
                ]),
              )),
          ],
        ));
      }),
    ]);
  }
}

class _ColorEdit extends StatelessWidget {
  const _ColorEdit({required this.label, required this.selected, required this.onChanged});
  final String label;
  final Color? selected;
  final ValueChanged<Color?> onChanged;

  @override
  Widget build(BuildContext context) {
    final hex = selected?.toARGB32().toRadixString(16).substring(2).toUpperCase();
    return OutlinedButton(
      onPressed: () async {
        final choice = await showDialog<({Color? color})>(context: context,
          builder: (context) => _ChooseColor(label: label, initial: hex));
        if (choice != null && context.mounted) onChanged(choice.color);
      },
      child: Row(children: [
        Expanded(child: Text(label)),
        if (selected != null) ...[
          Icon(Icons.circle, size: 15, color: selected),
          const SizedBox(width: 6),
        ],
        Text(hex == null ? 'Default' : '#$hex'),
      ]),
    );
  }
}

class _ChooseColor extends StatefulWidget {
  const _ChooseColor({required this.label, required this.initial});
  final String label;
  final String? initial;
  @override
  State<_ChooseColor> createState() => _ChooseColorState();
}

class _ChooseColorState extends State<_ChooseColor> {
  late final _controller = TextEditingController(text: widget.initial ?? '');
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const presets = <(String, String)>[
      ('Rose', 'F6B9D4'), ('Lavender', 'C6B8EF'), ('Sky', 'B0D6F5'),
      ('Mint', 'B7E4D1'), ('White', 'FFFFFF'), ('Ink', '231A25'),
    ];
    final normalized = _controller.text.trim().replaceFirst(RegExp(r'^#'), '');
    final parsed = RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(normalized)
        ? Color(0xff000000 | int.parse(normalized, radix: 16)) : null;
    return AlertDialog(
      title: Text(widget.label),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Wrap(spacing: 5, children: [
          for (final (name, value) in presets)
            ChoiceChip(label: Text(name), selected: normalized.toUpperCase() == value,
              onSelected: (_) => setState(() => _controller.text = value)),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _controller, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Custom hex color',
            hintText: 'F6B9D4', prefixText: '#', helperText: 'Enter 6 hex digits')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, (color: null as Color?)),
          child: const Text('Use default')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: parsed == null ? null :
          () => Navigator.pop(context, (color: parsed)), child: const Text('Apply')),
      ],
    );
  }
}
