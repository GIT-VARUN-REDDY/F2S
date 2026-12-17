import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/chat_packs.dart';

Future<({String kind, String value})?> showPairzeeMediaTray(
  BuildContext context, {
  required String initialTab,
}) => showModalBottomSheet<({String kind, String value})>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _MediaTray(initialTab: initialTab),
);

Widget? buildPairzeeChatMedia(
  BuildContext context, {
  required String kind,
  required String value,
}) {
  final item = pairzeePackItemForMessage(kind, value);
  if (item == null) return null;
  return SizedBox.square(
    dimension: item.gif ? 148 : 112,
    child: Semantics(
      image: true,
      label: item.label,
      child: RepaintBoundary(child: TickerMode(
        enabled: !MediaQuery.disableAnimationsOf(context),
        child: _PackImage(item: item, load: true),
      )),
    ),
  );
}

class _PackImage extends StatefulWidget {
  const _PackImage({required this.item, required this.load});
  final PairzeePackItem item;
  final bool load;

  @override
  State<_PackImage> createState() => _PackImageState();
}

class _PackImageState extends State<_PackImage> {
  Future<File>? _image;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant _PackImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item != widget.item || oldWidget.load != widget.load) _refresh();
  }

  void _refresh() {
    _image = widget.load && !widget.item.bundled
        ? PairzeePackStore.instance.obtain(widget.item) : null;
  }

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => Center(child: Text(widget.item.symbol,
        style: const TextStyle(fontSize: 30)));
    if (widget.item.bundled) {
      return Image.asset(widget.item.builtinAsset, fit: BoxFit.contain,
          excludeFromSemantics: true, errorBuilder: (context, error, stackTrace) => placeholder());
    }
    if (_image == null) return placeholder();
    return FutureBuilder<File>(future: _image, builder: (context, snapshot) {
      final file = snapshot.data;
      if (snapshot.hasError) {
        return Tooltip(
          message: 'Tap to retry loading ${widget.item.label}',
          child: IconButton(
            onPressed: () => setState(_refresh),
            icon: const Icon(Icons.refresh),
          ),
        );
      }
      return file == null
          ? placeholder()
          : Image.file(file, fit: BoxFit.contain, excludeFromSemantics: true,
              errorBuilder: (context, error, stackTrace) => placeholder());
    });
  }
}

class _MediaTray extends StatefulWidget {
  const _MediaTray({required this.initialTab});
  final String initialTab;

  @override
  State<_MediaTray> createState() => _MediaTrayState();
}

class _MediaTrayState extends State<_MediaTray> {
  late String _tab;
  final _installed = <String>{'Starter'};
  final _busy = <String>{};
  final _errors = <String>{};
  var _favorites = <String>{};
  var _recent = <String>[];
  bool _manage = false;
  late final Future<SharedPreferences> _prefs;
  static const _favoriteKey = 'pairzee.packs.v1.favorites';
  static const _recentKey = 'pairzee.packs.v1.recents';

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab == 'gifs' ? 'gifs' : 'stickers';
    _prefs = SharedPreferences.getInstance();
    _readPacks();
  }

  Future<void> _readPacks() async {
    try {
      final prefs = await _prefs;
      if (!mounted) return;
      setState(() {
        _favorites = (prefs.getStringList(_favoriteKey) ?? []).toSet();
        _recent = prefs.getStringList(_recentKey) ?? [];
      });
      for (final pack in pairzeePacks) {
        final found = await PairzeePackStore.instance.installed(pack);
        if (found && mounted) setState(() => _installed.add(pack.title));
      }
    } on Exception {
      // Starter stickers and emoji remain usable without disk access.
    }
  }

  Future<void> _favorite(PairzeePackItem item) async {
    setState(() {
      if (!_favorites.add(item.id)) _favorites.remove(item.id);
    });
    try {
      await (await _prefs).setStringList(_favoriteKey, _favorites.toList());
    } on Exception {
      // The current tray remains usable.
    }
  }

  Future<void> _choose(PairzeePackItem item) async {
    final next = [item.id, ..._recent.where((id) => id != item.id)].take(12).toList();
    try {
      await (await _prefs).setStringList(_recentKey, next);
    } on Exception {
      // A preference write must not block sending.
    }
    if (!mounted) return;
    Navigator.pop(context, (kind: item.gif ? 'gif' : 'sticker', value: item.wireValue));
  }

  Future<void> _changePack(PairzeePack pack, {required bool remove}) async {
    if (!_busy.add(pack.title)) return;
    setState(() => _errors.remove(pack.title));
    try {
      if (remove) {
        await PairzeePackStore.instance.remove(pack);
      } else {
        await PairzeePackStore.instance.install(pack);
      }
      if (!mounted) return;
      setState(() {
        if (remove) {
          _installed.remove(pack.title);
        } else {
          _installed.add(pack.title);
        }
      });
    } on Exception {
      if (mounted) setState(() => _errors.add(pack.title));
    } finally {
      if (mounted) setState(() => _busy.remove(pack.title));
    }
  }

  Widget _item(PairzeePackItem item, bool installed) => Semantics(
    button: installed,
    label: item.label,
    child: Tooltip(
      message: installed ? '${item.label} · hold to favorite' : item.label,
      child: InkWell(
        onTap: installed ? () => _choose(item) : null,
        onLongPress: installed ? () => _favorite(item) : null,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox.square(
          dimension: 62,
          child: Stack(children: [
            Positioned.fill(child: _PackImage(item: item, load: installed)),
            if (_favorites.contains(item.id))
              const Positioned(right: 0, top: 0, child: Icon(Icons.star, size: 13)),
          ]),
        ),
      ),
    ),
  );

  Widget _pack(PairzeePack pack) {
    final onDisk = _installed.contains(pack.title);
    final builtIn = pack.items.every((item) => item.bundled);
    final busy = _busy.contains(pack.title);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(pack.title, style: Theme.of(context).textTheme.titleMedium),
        if (!_manage)
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final item in pack.items) _item(item, onDisk),
          ]),
        if (!builtIn && (!onDisk || _manage))
          TextButton.icon(
            onPressed: busy ? null : () => _changePack(pack, remove: onDisk),
            icon: Icon(onDisk ? Icons.delete_outline : Icons.download_outlined),
            label: Text(busy ? 'Working…' : onDisk ? 'Remove pack' :
                'Download pack · ${(pack.downloadBytes / 1024).ceil()} KB'),
          ),
        if (_manage && onDisk && !builtIn)
          FutureBuilder<int>(
            future: PairzeePackStore.instance.storedBytes(pack),
            builder: (context, snapshot) => Text(
              snapshot.hasData ? '${(snapshot.data! / 1024).ceil()} KB on this device' : '',
            ),
          ),
        if (_errors.contains(pack.title))
          const Text('Couldn’t finish. Try again when you’re connected.'),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = pairzeePacks.where((p) => _manage ||
        p.items.first.gif == (_tab == 'gifs')).toList();
    final installedIds = pairzeePacks.where((p) => _installed.contains(p.title))
        .expand((p) => p.items).map((e) => e.id).toSet();
    final byId = {for (final item in pairzeePackItems) item.id: item};
    final recent = _recent.map((id) => byId[id]).whereType<PairzeePackItem>()
        .where((item) => installedIds.contains(item.id) && item.gif == (_tab == 'gifs')).toList();
    final favorites = pairzeePackItems.where((item) =>
        _favorites.contains(item.id) && installedIds.contains(item.id) &&
        item.gif == (_tab == 'gifs')).toList();
    const emojis = ['😊','😂','🥹','😅','😍','❤️','✨','👋','🙌','👍','🤗','🎉',
      '🔥','💛','🌙','😴','😭','😮','🙂','💭','🫂','🫶','😎','🎮','🎬','🍿'];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .56,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(child: Text(_manage ? 'Manage packs' : 'Chat media',
                style: Theme.of(context).textTheme.titleLarge)),
            TextButton(
              onPressed: () => setState(() => _manage = !_manage),
              child: Text(_manage ? 'Done' : 'Manage packs'),
            ),
          ]),
        ),
        if (!_manage)
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'stickers', label: Text('Stickers')),
              ButtonSegment(value: 'emoji', label: Text('Emoji')),
              ButtonSegment(value: 'gifs', label: Text('GIFs')),
            ],
            selected: {_tab},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => setState(() => _tab = selection.first),
          ),
        Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
          if (!_manage && _tab == 'emoji')
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final emoji in emojis)
                IconButton(
                  tooltip: 'Insert $emoji',
                  onPressed: () => Navigator.pop(context, (kind: 'emoji', value: emoji)),
                  icon: Text(emoji, style: const TextStyle(fontSize: 24)),
                ),
            ])
          else ...[
            if (!_manage && recent.isNotEmpty) ...[
              const Text('Recent'),
              Wrap(children: [for (final item in recent) _item(item, true)]),
            ],
            if (!_manage && favorites.isNotEmpty) ...[
              const Text('Favorites'),
              Wrap(children: [for (final item in favorites) _item(item, true)]),
            ],
            for (final p in list) _pack(p),
          ],
        ])),
      ]),
    );
  }
}
