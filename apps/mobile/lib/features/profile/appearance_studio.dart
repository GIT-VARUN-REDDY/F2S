import 'package:flutter/material.dart';

import '../../theme/appearance_colors.dart';
import '../../theme/pairzee_templates.dart';
import '../../theme/pairzee_theme.dart';
import '../pair/chat_sheet.dart' show ChatBubbleAppearance;

class AppearanceStudio extends StatefulWidget {
  const AppearanceStudio({
    super.key, required this.initial, required this.initialBrightness,
    required this.onSave,
  });
  final PairzeeAppearance initial;
  final Brightness initialBrightness;
  final Future<bool> Function(PairzeeAppearance) onSave;

  @override
  State<AppearanceStudio> createState() => _AppearanceStudioState();
}

class _AppearanceStudioState extends State<AppearanceStudio> {
  late PairzeeTemplate _selected = PairzeeTemplate.forAppearance(widget.initial);
  late Brightness _previewMode = widget.initialBrightness;
  bool _saving = false;
  bool _failed = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() { _saving = true; _failed = false; });
    var ok = false;
    try { ok = await widget.onSave(_selected.appearance); } catch (_) {}
    if (!mounted) return;
    setState(() { _saving = false; _failed = !ok; });
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Theme templates')),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text('A new look for Pairzee', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            const Text('Each template styles the whole app, including PairSpace and chat. Preview both modes before applying.'),
            const SizedBox(height: 12),
            SegmentedButton<Brightness>(
              segments: const [
                ButtonSegment(value: Brightness.light, label: Text('Light preview')),
                ButtonSegment(value: Brightness.dark, label: Text('Dark preview')),
              ],
              selected: {_previewMode},
              onSelectionChanged: _saving ? null : (modes) => setState(() => _previewMode = modes.single),
            ),
            const SizedBox(height: 16),
            _TemplatePreview(template: _selected, brightness: _previewMode),
            const SizedBox(height: 12),
            for (final preset in PairzeeTemplate.values)
              Semantics(
                selected: preset == _selected,
                child: ListTile(
                  key: ValueKey('template-${preset.id}'),
                  title: Text(preset.title),
                  subtitle: Text(preset.description),
                  leading: CircleAvatar(
                    backgroundColor: buildPairzeeTheme(_previewMode, appearance: preset.appearance.forBrightness(_previewMode)).colorScheme.primary,
                  ),
                  trailing: Icon(preset == _selected ? Icons.check_circle : Icons.circle_outlined),
                  onTap: _saving ? null : () => setState(() { _selected = preset; _failed = false; }),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_failed)
              Semantics(
                liveRegion: true,
                child: const Text('Could not apply the template. Try again.'),
              ),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                TextButton(onPressed: _saving ? null : () => Navigator.of(context).maybePop(), child: const Text('Cancel')),
                FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Applying…' : 'Apply template')),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _TemplatePreview extends StatelessWidget {
  const _TemplatePreview({required this.template, required this.brightness});
  final PairzeeTemplate template;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) => Theme(
    data: buildPairzeeTheme(brightness, appearance: template.appearance.forBrightness(brightness)),
    child: Builder(builder: (context) {
      final c = PairzeeColors.of(context);
      Widget bubble(String label, {required bool mine}) {
        final spec = ChatBubbleAppearance.resolve(context, mine: mine);
        return Align(
          alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: DecoratedBox(
            decoration: BoxDecoration(color: spec.fill, gradient: spec.gradient, borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(label, style: TextStyle(color: spec.text)),
            ),
          ),
        );
      }
      return DecoratedBox(
        key: const ValueKey('theme-template-preview'),
        decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(22), border: Border.all(color: c.edge)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(template.title, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: c.ink)),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(color: c.glassSolid, borderRadius: BorderRadius.circular(18)),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Icon(Icons.favorite_rounded, color: c.ember),
                        const SizedBox(width: 8),
                        Expanded(child: Text('PairSpace', style: TextStyle(color: c.ink, fontWeight: FontWeight.w600))),
                      ]),
                      const SizedBox(height: 10),
                      bubble('Want to watch together?', mine: false),
                      const SizedBox(height: 6),
                      bubble('Pick a video!', mine: true),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }),
  );
}
