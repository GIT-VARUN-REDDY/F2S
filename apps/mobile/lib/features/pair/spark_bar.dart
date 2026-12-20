import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart' show kEmojiBursts;
import '../../theme/pairzee_theme.dart';

/// Keep in sync with the realtime spark schema. No text, standalone
/// modifiers, or multiple glyphs are accepted.
abstract final class SparkPreferences {
  static const maxCustom = 6;
  static const _unit =
      r'(?:\p{Emoji_Modifier_Base}\uFE0F?\p{Emoji_Modifier}|\p{Extended_Pictographic}\uFE0F?)';
  static final _pattern = RegExp(
    '^(?:$_unit(?:\\u200D$_unit){0,7}|'
    r'\p{Regional_Indicator}{2}|[#*0-9]\uFE0F?\u20E3|'
    r'\u{1F3F4}[\u{E0061}-\u{E007A}]{2,7}\u{E007F})$',
    unicode: true,
  );

  static String? parse(Object? input) {
    if (input is! String || input.isEmpty || input.length > 32 ||
        input != input.trim() || !_pattern.hasMatch(input)) {
      return null;
    }
    return input;
  }

  static String _identity(String emoji) => emoji.replaceAll('\uFE0F', '');

  static List<String> shortcuts(Iterable<String> values) {
    final seen = kEmojiBursts.map(_identity).toSet();
    return values
        .map(parse)
        .whereType<String>()
        .where((emoji) => seen.add(_identity(emoji)))
        .take(maxCustom)
        .toList(growable: false);
  }

  static String _key(String userId) => 'pairzee.custom_sparks.$userId';

  static Future<List<String>> load(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return shortcuts(prefs.getStringList(_key(userId)) ?? const []);
  }

  static Future<bool> save(String userId, List<String> values) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setStringList(_key(userId), shortcuts(values));
  }
}

class PairzeeSparkBar extends StatefulWidget {
  const PairzeeSparkBar({super.key, required this.userId, required this.onSend});

  final String? userId;
  final ValueChanged<String> onSend;

  @override
  State<PairzeeSparkBar> createState() => _PairzeeSparkBarState();
}

class _PairzeeSparkBarState extends State<PairzeeSparkBar> {
  List<String> _custom = const [];
  bool _ready = false;
  bool _saving = false;
  int _scope = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PairzeeSparkBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) _load();
  }

  Future<void> _load() async {
    final id = widget.userId;
    final scope = ++_scope;
    _custom = const [];
    _ready = _saving = false;
    if (id == null) return;
    List<String> custom;
    try {
      custom = await SparkPreferences.load(id);
    } catch (_) {
      custom = const [];
    }
    if (!mounted || scope != _scope) return;
    setState(() {
      _custom = custom;
      _ready = true;
    });
  }

  Future<void> _edit() async {
    final id = widget.userId;
    if (id == null || !_ready || _saving) return;
    final scope = _scope;
    final next = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SparkEditor(initial: _custom),
    );
    if (!mounted || scope != _scope || next == null) return;
    setState(() => _saving = true);
    var saved = false;
    try {
      saved = await SparkPreferences.save(id, next);
    } catch (_) {
      // Keep the last saved set if preferences could not be written.
    }
    if (!mounted || scope != _scope) return;
    setState(() {
      _saving = false;
      if (saved) _custom = next;
    });
    if (!saved) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        content: Text('Couldn’t save your sparks. Try again.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const SizedBox(width: 8),
          Flexible(child: Text('Send a spark', style: TextStyle(color: c.ink2))),
          const SizedBox(width: 2),
          TextButton(onPressed: _ready && !_saving ? _edit : null,
              child: const Text('Edit')),
        ]),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final emoji in [...kEmojiBursts, ..._custom])
              IconButton(
                key: ValueKey('spark-send-$emoji'),
                tooltip: 'Send $emoji',
                onPressed: () => widget.onSend(emoji),
                icon: Text(emoji, style: pairzeeEmojiStyle.copyWith(fontSize: 20)),
              ),
          ]),
        ),
      ],
    );
  }
}

class _SparkEditor extends StatefulWidget {
  const _SparkEditor({required this.initial});
  final List<String> initial;

  @override
  State<_SparkEditor> createState() => _SparkEditorState();
}

class _SparkEditorState extends State<_SparkEditor> {
  static const _suggestions = ['✨', '🫶', '💜', '🥹', '🌙', '💯', '🙌', '🌻'];
  late List<String> _custom = List.of(widget.initial);
  final _entry = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  void _add(String raw) {
    final emoji = SparkPreferences.parse(raw.trim());
    if (emoji == null) {
      setState(() => _error = 'Enter one emoji.');
      return;
    }
    if (_custom.length >= SparkPreferences.maxCustom) {
      setState(() => _error = 'Remove a custom spark before adding another.');
      return;
    }
    final next = SparkPreferences.shortcuts([..._custom, emoji]);
    if (next.length == _custom.length) {
      setState(() => _error = 'That spark is already available.');
      return;
    }
    setState(() {
      _custom = next;
      _error = null;
    });
    _entry.clear();
  }

  void _save() {
    if (_entry.text.trim().isNotEmpty) {
      final before = _custom.length;
      _add(_entry.text);
      if (_custom.length == before) return;
    }
    Navigator.pop(context, _custom);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit your sparks', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Add up to 6 shortcuts. The original sparks stay available.'),
            const SizedBox(height: 16),
            if (_custom.isNotEmpty) ...[
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final emoji in _custom)
                  InputChip(
                    label: Text(emoji, style: pairzeeEmojiStyle),
                    deleteButtonTooltipMessage: 'Remove $emoji',
                    onDeleted: () => setState(() {
                      _custom = _custom.where((e) => e != emoji).toList();
                      _error = null;
                    }),
                  ),
              ]),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const ValueKey('custom-spark-input'),
              controller: _entry,
              maxLength: 8,
              decoration: InputDecoration(
                labelText: 'Type or paste an emoji',
                counterText: '',
                errorText: _error,
                suffixIcon: IconButton(
                  tooltip: 'Add spark',
                  onPressed: () => _add(_entry.text),
                  icon: const Icon(Icons.add_rounded),
                ),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: _add,
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final emoji in _suggestions)
                Tooltip(
                  message: 'Add $emoji',
                  child: ActionChip(label: Text(emoji, style: pairzeeEmojiStyle), onPressed: () => _add(emoji)),
                ),
            ]),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: _save, child: const Text('Save sparks')),
            ),
          ],
        ),
      ),
    ),
  );
}
