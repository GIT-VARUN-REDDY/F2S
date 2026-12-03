import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';

class ChatSheet extends StatefulWidget {
  const ChatSheet({super.key, required this.appState});
  final AppState appState;

  @override
  State<ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<ChatSheet> {
  final List<ChatMessageDto> _messages = [];
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final AudioRecorder _rec = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();

  bool _loading = true;
  bool _loadingMore = false;
  String? _nextCursor;
  bool _recording = false;
  DateTime? _recStart;
  bool _partnerTyping = false;
  String? _playingId;
  ChatMessageDto? _replyTo;
  StreamSubscription? _s1, _s2, _s3, _s4, _s5;
  Timer? _typingTimer;

  @override
  void initState() {
    super.initState();
    widget.appState.setChatOpen(true);
    _load();
    _s1 = widget.appState.onChatMessage.listen((m) {
      if (!mounted) return;
      setState(() {
        final idx = m.clientId != null ? _messages.indexWhere((x) => x.clientId == m.clientId || x.id == m.id) : _messages.indexWhere((x) => x.id == m.id);
        if (idx >= 0) {
          _messages[idx] = m;
        } else {
          _messages.add(m);
        }
      });
      _markRead();
      _scrollBottom();
    });
    _s2 = widget.appState.onChatPatch.listen((raw) {
      if (!mounted) return;
      setState(() {
        final idx = _messages.indexWhere((m) => m.id == raw['id']);
        if (idx >= 0) {
          final m = _messages[idx];
          _messages[idx] = ChatMessageDto(
            id: m.id,
            pairId: m.pairId,
            senderId: m.senderId,
            kind: m.kind,
            text: (raw['text'] as String?) ?? m.text,
            createdAt: m.createdAt,
            editedAt: raw['editedAt'] as String?,
            media: m.media,
            reactions: m.reactions,
            replyTo: m.replyTo,
          );
        }
      });
    });
    _s3 = widget.appState.onChatDelete.listen((raw) {
      if (mounted) setState(() => _messages.removeWhere((m) => m.id == raw['id']));
    });
    _s4 = widget.appState.onChatReact.listen((raw) {
      if (!mounted) return;
      setState(() {
        final idx = _messages.indexWhere((m) => m.id == raw['id']);
        if (idx >= 0) {
          final m = _messages[idx];
          final nextReact = Map<String, String>.from(m.reactions);
          final uid = '${raw['userId']}';
          final em = '${raw['emoji']}';
          if (nextReact[uid] == em) {
            nextReact.remove(uid);
          } else {
            nextReact[uid] = em;
          }
          _messages[idx] = ChatMessageDto(
            id: m.id,
            pairId: m.pairId,
            senderId: m.senderId,
            kind: m.kind,
            text: m.text,
            createdAt: m.createdAt,
            editedAt: m.editedAt,
            media: m.media,
            reactions: nextReact,
            replyTo: m.replyTo,
          );
        }
      });
    });
    _s5 = widget.appState.onTyping.listen((raw) {
      if (!mounted) return;
      if (raw['userId'] != widget.appState.user?.id) {
        setState(() => _partnerTyping = raw['typing'] == true);
      }
    });
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingId = null);
    });
  }

  @override
  void dispose() {
    widget.appState.setChatOpen(false);
    _s1?.cancel();
    _s2?.cancel();
    _s3?.cancel();
    _s4?.cancel();
    _s5?.cancel();
    _typingTimer?.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    _rec.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await ApiClient.chatMessages();
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(res.items.reversed);
        _nextCursor = res.nextCursor;
        _loading = false;
      });
      _markRead();
      _scrollBottom();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingMore || _nextCursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final res = await ApiClient.chatMessages(before: _nextCursor);
      if (!mounted) return;
      setState(() {
        _messages.insertAll(0, res.items.reversed);
        _nextCursor = res.nextCursor;
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _markRead() {
    final last = _messages.where((m) => m.senderId != null && m.senderId != widget.appState.user?.id).lastOrNull;
    if (last == null) return;
    final sock = widget.appState.socket;
    if (sock != null && widget.appState.socketConnected) {
      sock.emit('chat:read', {'upTo': last.id});
    } else {
      unawaited(ApiClient.markChatReadRest().catchError((_) {}));
    }
  }

  void _scrollBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  void _sendPayload(Map<String, dynamic> payload) {
    final reply = _replyTo == null
        ? null
        : {
            'id': _replyTo!.id,
            'senderId': _replyTo!.senderId,
            'kind': _replyTo!.kind,
            'text': _replyTo!.text.substring(0, _replyTo!.text.length.clamp(0, 120)),
          };
    setState(() => _replyTo = null);
    final body = {
      ...payload,
      'clientId': '${DateTime.now().microsecondsSinceEpoch}',
      if (reply != null) 'replyTo': reply,
    };
    final sock = widget.appState.socket;
    if (sock != null && widget.appState.socketConnected) {
      sock.emitWithAck('chat:send', body, ack: (_) {});
      return;
    }
    unawaited(
      ApiClient.sendChatMessageRest(body).then((msg) {
        if (!mounted || msg == null) return;
        setState(() {
          if (_messages.indexWhere((x) => x.id == msg.id) < 0) _messages.add(msg);
        });
        _scrollBottom();
      }).catchError((e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }),
    );
  }

  Future<void> _sendPhoto() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
      if (x == null) return;
      final dto = await ApiClient.uploadMedia(File(x.path), 'chat_image');
      _sendPayload({
        'kind': 'image',
        'media': {'publicId': dto.publicId, 'width': dto.width, 'height': dto.height},
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _toggleRecord() async {
    try {
      if (_recording) {
        final path = await _rec.stop();
        final dur = _recStart == null ? 1.0 : (DateTime.now().difference(_recStart!).inMilliseconds / 1000).clamp(0.5, 299.0);
        setState(() => _recording = false);
        if (path != null && path.isNotEmpty) {
          final dto = await ApiClient.uploadMedia(File(path), 'chat_voice');
          _sendPayload({
            'kind': 'voice',
            'media': {'publicId': dto.publicId, 'duration': dur},
          });
        }
      } else {
        if (!await _rec.hasPermission()) return;
        final dir = await getTemporaryDirectory();
        final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
        setState(() {
          _recording = true;
          _recStart = DateTime.now();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _recording = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _editMessage(ChatMessageDto m) async {
    final editCtrl = TextEditingController(text: m.text);
    final nextText = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit message'),
        content: TextField(controller: editCtrl, autofocus: true, maxLines: 3),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, editCtrl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    editCtrl.dispose();
    if (nextText != null && nextText.isNotEmpty && nextText != m.text) {
      widget.appState.socket?.emit('chat:edit', {'id': m.id, 'text': nextText});
    }
  }

  String _dayHeader(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${dt.day}/${dt.month}/${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final meId = widget.appState.user!.id;
    final partnerName = widget.appState.pair?.partner.name ?? 'Partner';

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: LiquidGlassCard(
        solid: true,
        radius: 28,
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
          child: Column(
            children: [
              Row(
                children: [
                  AvatarBadge(
                    name: partnerName,
                    photoUrl: widget.appState.pair?.partner.photos.firstOrNull?.thumb,
                    size: 36,
                    isOnline: widget.appState.pair?.partner.isOnline,
                    showPresence: true,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(partnerName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        Text(_partnerTyping ? 'typing...' : ((widget.appState.pair?.partner.isOnline ?? false) ? 'Online' : 'Offline'), style: TextStyle(fontSize: 12, color: c.ink3)),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                ],
              ),
              const Divider(height: 16),
              Expanded(
                child: _loading
                    ? const Center(child: PairzeeDotLoader(label: 'Loading chat'))
                    : _messages.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Break the ice ✨', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      'Two truths and a lie?',
                                      'What made your week?',
                                      'Pick our first game!',
                                    ]
                                        .map(
                                          (q) => ActionChip(
                                            label: Text(q),
                                            onPressed: () => _sendPayload({'kind': 'text', 'text': q}),
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scroll,
                            itemCount: _messages.length + (_nextCursor != null ? 1 : 0),
                            itemBuilder: (_, i) {
                              if (_nextCursor != null && i == 0) {
                                return Center(
                                  child: TextButton(
                                    onPressed: _loadingMore ? null : _loadOlder,
                                    child: Text(_loadingMore ? 'Loading...' : 'Load older messages'),
                                  ),
                                );
                              }
                              final msgIdx = _nextCursor != null ? i - 1 : i;
                              final m = _messages[msgIdx];
                              final dayLabel = _dayHeader(m.createdAt);
                              final prevDay = msgIdx > 0 ? _dayHeader(_messages[msgIdx - 1].createdAt) : '';
                              final showDay = dayLabel.isNotEmpty && dayLabel != prevDay;
                          final mine = m.senderId == meId;
                          if (m.senderId == null || m.kind == 'system') {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Text(m.text, style: TextStyle(fontSize: 12, color: c.ink3)),
                              ),
                            );
                          }
                          final mediaUrl = m.media?['url'] as String?;
                          final bubble = GestureDetector(
                            onLongPress: () => showModalBottomSheet<void>(
                              context: context,
                              backgroundColor: Colors.transparent,
                              builder: (ctx) => LiquidGlassCard(
                                solid: true,
                                margin: const EdgeInsets.all(12),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                      children: ['❤️', '😂', '🔥', '👍', '🎉']
                                          .map((e) => TextButton(
                                                onPressed: () {
                                                  widget.appState.socket?.emit('chat:react', {'id': m.id, 'emoji': e});
                                                  Navigator.pop(ctx);
                                                },
                                                child: Text(e, style: const TextStyle(fontSize: 22)),
                                              ))
                                          .toList(),
                                    ),
                                    ListTile(
                                      leading: const Icon(Icons.reply_rounded),
                                      title: const Text('Reply'),
                                      onTap: () {
                                        Navigator.pop(ctx);
                                        setState(() => _replyTo = m);
                                      },
                                    ),
                                    if (mine && m.kind == 'text')
                                      ListTile(
                                        leading: const Icon(Icons.edit_outlined),
                                        title: const Text('Edit'),
                                        onTap: () {
                                          Navigator.pop(ctx);
                                          _editMessage(m);
                                        },
                                      ),
                                    if (mine)
                                      ListTile(
                                        leading: const Icon(Icons.delete_outline_rounded),
                                        title: const Text('Delete'),
                                        onTap: () {
                                          widget.appState.socket?.emit('chat:delete', {'id': m.id});
                                          Navigator.pop(ctx);
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            child: Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.72),
                                decoration: BoxDecoration(
                                  gradient: mine ? c.brandGrad : null,
                                  color: mine ? null : c.glass2,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (m.kind == 'image' && mediaUrl != null)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.network(mediaUrl, width: 210, fit: BoxFit.cover),
                                      )
                                    else if (m.kind == 'voice' && mediaUrl != null)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                            icon: Icon(_playingId == m.id ? Icons.stop_rounded : Icons.play_arrow_rounded, color: mine ? c.onAccent : c.ink),
                                            onPressed: () async {
                                              if (_playingId == m.id) {
                                                await _player.stop();
                                                setState(() => _playingId = null);
                                              } else {
                                                await _player.play(UrlSource(mediaUrl));
                                                setState(() => _playingId = m.id);
                                              }
                                            },
                                          ),
                                          const SizedBox(width: 8),
                                          Text('Voice note', style: TextStyle(color: mine ? c.onAccent : c.ink, fontWeight: FontWeight.w600)),
                                        ],
                                      )
                                    else
                                      Text(
                                        m.kind == 'game_invite' ? 'Game invite (${m.game?['type'] ?? 'game'})' : m.text,
                                        style: TextStyle(color: mine ? c.onAccent : c.ink, fontWeight: mine ? FontWeight.w600 : FontWeight.w400),
                                      ),
                                    if (m.reactions.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(m.reactions.values.join(' '), style: const TextStyle(fontSize: 13)),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                          if (!showDay) return bubble;
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(color: c.glass, borderRadius: BorderRadius.circular(99)),
                                  child: Text(dayLabel, style: TextStyle(fontSize: 11, color: c.ink3, fontWeight: FontWeight.w600)),
                                ),
                              ),
                              bubble,
                            ],
                          );
                        },
                      ),
              ),
              if (_replyTo != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  color: c.glass,
                  child: Row(
                    children: [
                      Expanded(child: Text('Replying to: ${_replyTo!.text}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                      IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() => _replyTo = null)),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  IconButton(onPressed: _sendPhoto, icon: const Icon(Icons.photo_outlined)),
                  IconButton(
                    onPressed: _toggleRecord,
                    icon: Icon(_recording ? Icons.stop_circle_rounded : Icons.mic_none_rounded, color: _recording ? c.danger : c.ink2),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      onChanged: (v) {
                        widget.appState.socket?.emit('chat:typing', {'typing': v.isNotEmpty});
                        _typingTimer?.cancel();
                        _typingTimer = Timer(const Duration(seconds: 2), () => widget.appState.socket?.emit('chat:typing', {'typing': false}));
                      },
                      decoration: InputDecoration(
                        hintText: _recording ? 'Recording voice note...' : 'Message...',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  PairzeeAccentIconButton(
                    tooltip: 'Send message',
                    onPressed: () {
                      final txt = _ctrl.text.trim();
                      if (txt.isEmpty) return;
                      _ctrl.clear();
                      widget.appState.socket?.emit('chat:typing', {'typing': false});
                      _sendPayload({'kind': 'text', 'text': txt});
                    },
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

