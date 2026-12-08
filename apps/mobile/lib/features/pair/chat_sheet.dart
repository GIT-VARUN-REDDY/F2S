import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/media_decode.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';
import 'chat_voice_recorder.dart';

class ChatSheet extends StatefulWidget {
  const ChatSheet({super.key, required this.appState});
  final AppState appState;

  @override
  State<ChatSheet> createState() => _ChatSheetState();
}

/// Readable on the chat sheet's solid glass surface in either theme.
class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.mine,
    required this.child,
  });

  final bool mine;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.72,
      ),
      decoration: BoxDecoration(
        gradient: mine ? colors.brandGrad : null,
        color: mine
            ? null
            : colors.isDark
                ? const Color(0xFF2A2342)
                : const Color(0xFFF4E6F3),
        border: mine ? null : Border.all(color: colors.edgeStrong),
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    );
  }
}

String _quoteLabel(ChatMessageDto message) => switch (message.kind) {
      'image' => 'Photo',
      'voice' => 'Voice note',
      'game_invite' => 'Game invite',
      _ => message.text.trim().isEmpty ? 'Message' : message.text.trim(),
    };

/// Displays the loaded original, never the stored copy of its text.
class ChatQuotePreview extends StatelessWidget {
  const ChatQuotePreview({
    super.key,
    required this.original,
    required this.mine,
    this.onJump,
  });

  final ChatMessageDto? original;
  final bool mine;
  final VoidCallback? onJump;

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    final color = mine ? colors.onAccent : colors.ink;
    final message = original;
    final action = message == null ? null : onJump;
    final radius = BorderRadius.circular(10);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Semantics(
        button: action != null,
        hint: action == null ? null : 'Jump to original message',
        child: Material(
          color: mine ? const Color(0x18000000) : colors.glass,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: action,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.reply_rounded, size: 14, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      message == null ? 'Original message unavailable' : _quoteLabel(message),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: color, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ChatHistoryUnavailable extends StatelessWidget {
  const ChatHistoryUnavailable({
    super.key,
    required this.hasCachedMessages,
    required this.onRetry,
  });

  final bool hasCachedMessages;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.center,
            children: [
              Text(hasCachedMessages
                  ? 'Chat couldn’t refresh. Showing saved messages.'
                  : 'Couldn’t load chat.'),
              TextButton(onPressed: onRetry, child: const Text('Retry loading chat')),
            ],
          ),
        ),
      );
}

class _ChatSheetState extends State<ChatSheet> with WidgetsBindingObserver {
  final List<ChatMessageDto> _messages = [];
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  late final ChatVoiceRecorder _voice;
  final AudioPlayer _player = AudioPlayer();

  bool _loading = true;
  bool _loadInFlight = false;
  bool _loadFailed = false;
  bool _quoteJumping = false;
  int _quoteJumpTicket = 0;
  final _messageAnchors = <String, GlobalKey>{};
  bool _loadingMore = false;
  String? _nextCursor;
  bool _partnerTyping = false;
  String? _playingId;
  ChatMessageDto? _replyTo;
  StreamSubscription? _s1, _s2, _s3, _s4, _s5;
  Timer? _typingTimer;
  bool _sending = false;
  Map<String, dynamic>? _failedSend;
  String? _sendError;
  late bool _connected;
  late final String? _pairAtOpen;
  late final String? _userAtOpen;

  bool get _samePair => widget.appState.user?.id == _userAtOpen &&
      widget.appState.user?.pairId == _pairAtOpen && _pairAtOpen != null;

  void _connectionChanged() {
    if (!_samePair) _voice.interrupt();
    final connected = widget.appState.socketConnected;
    if (connected == _connected) return;
    _connected = connected;
    if (connected && _samePair) unawaited(_load());
  }

  void _putMessage(ChatMessageDto m) {
    if (!_samePair || m.pairId != _pairAtOpen) return;
    final idx = _messages.indexWhere((x) => x.id == m.id ||
        (m.clientId != null && x.clientId == m.clientId && x.senderId == m.senderId));
    if (idx >= 0) {
      _messages[idx] = m;
    } else {
      _messages.add(m);
    }
    widget.appState.rememberChat(m);
  }


  @override
  void initState() {
    super.initState();
    _pairAtOpen = widget.appState.user?.pairId;
    _userAtOpen = widget.appState.user?.id;
    _connected = widget.appState.socketConnected;
    _messages.addAll(widget.appState.recentChat);
    _voice = ChatVoiceRecorder(
      canUse: () => mounted && _samePair && !_sending && _failedSend == null,
      send: _sendVoice,
    )..addListener(_voiceChanged);
    WidgetsBinding.instance.addObserver(this);
    widget.appState.addListener(_connectionChanged);
    _load();
    _s1 = widget.appState.onChatMessage.listen((m) {
      if (!mounted || !_samePair) return;
      setState(() {
        _putMessage(m);
        if (m.senderId == _userAtOpen && m.clientId == _failedSend?['clientId']) {
          _failedSend = null;
          _sendError = null;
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
            clientId: m.clientId,
            pairId: m.pairId,
            senderId: m.senderId,
            kind: m.kind,
            text: (raw['text'] as String?) ?? m.text,
            createdAt: m.createdAt,
            editedAt: raw['editedAt'] as String?,
            media: m.media,
            reactions: m.reactions,
            replyTo: m.replyTo,
            replyToId: m.replyToId,
          );
          widget.appState.rememberChat(_messages[idx]);
        }
      });
    });
    _s3 = widget.appState.onChatDelete.listen((raw) {
      final id = raw['id'];
      if (!mounted || !_samePair || id is! String) return;
      setState(() {
        _messages.removeWhere((m) => m.id == id);
        _messageAnchors.remove(id);
        if (_replyTo?.id == id) _replyTo = null;
      });
      widget.appState.forgetChat(id);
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
            clientId: m.clientId,
            pairId: m.pairId,
            senderId: m.senderId,
            kind: m.kind,
            text: m.text,
            createdAt: m.createdAt,
            editedAt: m.editedAt,
            media: m.media,
            reactions: nextReact,
            replyTo: m.replyTo,
            replyToId: m.replyToId,
          );
          widget.appState.rememberChat(_messages[idx]);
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
    widget.appState.removeListener(_connectionChanged);
    _s1?.cancel();
    _s2?.cancel();
    _s3?.cancel();
    _s4?.cancel();
    _s5?.cancel();
    _typingTimer?.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _voice.removeListener(_voiceChanged);
    _voice.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loadInFlight || !_samePair) return;
    _loadInFlight = true;
    if (_loadFailed) {
      setState(() {
        _loadFailed = false;
        _loading = _messages.isEmpty;
      });
    }
    final knownText = _messages.where((m) => m.kind == 'text').map((m) => m.id).toSet();
    try {
      final res = await ApiClient.chatMessages();
      if (!mounted || !_samePair) return;
      setState(() {
        if (res.deliveryPreview && res.nextCursor == null) {
          final savedIds = res.items.map((m) => m.id).toSet();
          _messages.removeWhere((m) {
            final gone = knownText.contains(m.id) && !savedIds.contains(m.id);
            if (gone) {
              widget.appState.forgetChat(m.id);
              _messageAnchors.remove(m.id);
              if (_replyTo?.id == m.id) _replyTo = null;
            }
            return gone;
          });
        }
        for (final m in res.items.reversed) {
          final old = _messages.where((x) => x.id == m.id).firstOrNull;
          if (old?.editedAt == null || (m.editedAt?.compareTo(old!.editedAt!) ?? -1) >= 0) {
            _putMessage(m);
          }
        }
        _messages.sort((a, b) => a.id.compareTo(b.id));
        _nextCursor = res.nextCursor;
        _loading = false;
      });
      _markRead();
      _scrollBottom();
    } catch (_) {
      if (mounted && _samePair) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    } finally {
      _loadInFlight = false;
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingMore || _nextCursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final res = await ApiClient.chatMessages(before: _nextCursor);
      if (!mounted) return;
      setState(() {
        for (final m in res.items.reversed) { _putMessage(m); }
        _messages.sort((a, b) => a.id.compareTo(b.id));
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
      if (mounted && !_quoteJumping && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _jumpToQuote(String id) async {
    final ticket = ++_quoteJumpTicket;
    _quoteJumping = true;
    try {
      // The list builds only nearby messages. Walk overlapping viewports until
      // the exact target is laid out; never assume message heights are equal.
      final visited = <int>{};
      for (var attempt = 0; attempt < 60; attempt++) {
        if (!mounted || !_samePair || ticket != _quoteJumpTicket || !_scroll.hasClients) return;
        final target = _messageAnchors[id]?.currentContext;
        if (target != null && target.mounted) {
          await Scrollable.ensureVisible(
            target,
            alignment: 0.25,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOut,
          );
          return;
        }
        final targetIndex = _messages.indexWhere((message) => message.id == id);
        if (targetIndex < 0) break;
        final firstMounted = _messages.indexWhere(
          (message) => _messageAnchors[message.id]?.currentContext != null,
        );
        if (firstMounted < 0) break;
        final position = _scroll.position;
        final direction = targetIndex < firstMounted ? -1 : 1;
        final next = (position.pixels + direction * position.viewportDimension * 0.8)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if ((next - position.pixels).abs() < 1 || !visited.add(next.round())) break;
        position.jumpTo(next);
        await WidgetsBinding.instance.endOfFrame;
      }
      if (mounted && _samePair && ticket == _quoteJumpTicket) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Couldn’t open the original message.')),
        );
      }
    } finally {
      if (ticket == _quoteJumpTicket) _quoteJumping = false;
    }
  }

  void _sendPayload(Map<String, dynamic> payload) {
    if (_sending || _failedSend != null || !_samePair) return;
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
    unawaited(_deliver(body));
  }

  Future<void> _deliver(Map<String, dynamic> body) async {
    if (!mounted || !_samePair || _sending) return;
    setState(() {
      _sending = true;
      _failedSend = null;
      _sendError = null;
    });
    try {
      final sock = widget.appState.socket;
      ChatMessageDto? message;
      if (sock?.connected == true) {
        final response = Completer<Object?>();
        sock!.emitWithAck('chat:send', body, ack: (raw) {
          if (!response.isCompleted) response.complete(raw);
        });
        final raw = await response.future.timeout(const Duration(seconds: 7));
        if (raw is! Map || raw['ok'] != true || raw['data'] is! Map) {
          throw StateError(raw is Map && raw['error'] is String
              ? raw['error'] as String : 'Pairzee couldn’t confirm delivery.');
        }
        message = ChatMessageDto.fromJson(Map<String, dynamic>.from(raw['data'] as Map));
      } else {
        message = await ApiClient.sendChatMessageRest(body);
      }
      if (message == null) throw StateError('Pairzee couldn’t confirm delivery.');
      if (_samePair) {
        widget.appState.rememberChat(message);
        if (mounted) {
          setState(() => _putMessage(message!));
          _scrollBottom();
        }
      }
    } catch (e) {
      if (!mounted || !_samePair) return;
      final wasSeen = _messages.any((m) => m.senderId == _userAtOpen &&
          m.clientId == body['clientId']);
      if (wasSeen) return;
      setState(() {
        _failedSend = body;
        _sendError = e is StateError ? e.message :
            e is ApiError ? e.message : 'Pairzee couldn’t confirm delivery.';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendPhoto() async {
    if (_sending || _failedSend != null || !_samePair) return;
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

  void _voiceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _voice.interrupt();
    }
  }

  Future<void> _sendVoice(File file, double duration) async {
    if (!mounted || !_samePair) throw StateError('Chat no longer available');
    final dto = await ApiClient.uploadMedia(file, 'chat_voice');
    if (!mounted || !_samePair || _sending || _failedSend != null ||
        dto.publicId.isEmpty) {
      throw StateError('Could not send the voice note');
    }
    _sendPayload({
      'kind': 'voice',
      'media': {'publicId': dto.publicId, 'duration': duration},
    });
  }

  String get _voiceStatus {
    final elapsed = _voice.elapsed.inSeconds;
    final minutes = elapsed ~/ 60;
    final seconds = (elapsed % 60).toString().padLeft(2, '0');
    return switch (_voice.phase) {
      ChatVoicePhase.idle => '',
      ChatVoicePhase.starting => 'Starting microphone…',
      ChatVoicePhase.recording => 'Recording $minutes:$seconds',
      ChatVoicePhase.stopping => 'Saving recording…',
      ChatVoicePhase.ready => 'Voice note ready',
      ChatVoicePhase.uploading => 'Uploading voice note…',
    };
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
    final messagesById = {for (final message in _messages) message.id: message};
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
              if (_failedSend case final failed?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Expanded(child: Text(_sendError ?? 'Message not confirmed.')),
                    TextButton(onPressed: () => unawaited(_deliver(failed)),
                      child: const Text('Retry')),
                    IconButton(tooltip: 'Discard failed message',
                      onPressed: () => setState(() { _failedSend = null; _sendError = null; }),
                      icon: const Icon(Icons.close)),
                  ]),
                ),
              if (_loadFailed && _messages.isNotEmpty)
                ChatHistoryUnavailable(hasCachedMessages: true, onRetry: _load),
              Expanded(
                child: _loading && _messages.isEmpty
                    ? const Center(child: PairzeeDotLoader(label: 'Loading chat'))
                    : _loadFailed && _messages.isEmpty
                        ? ChatHistoryUnavailable(hasCachedMessages: false, onRetry: _load)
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
                            findChildIndexCallback: (key) {
                              if (key is! ValueKey<String>) return null;
                              final index = _messages.indexWhere((message) => message.id == key.value);
                              return index < 0 ? null : index + (_nextCursor == null ? 0 : 1);
                            },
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
                          final replyId = m.quotedMessageId;
                          final original = replyId == null || replyId == m.id
                              ? null
                              : messagesById[replyId];
                          final bubble = GestureDetector(
                            key: _messageAnchors.putIfAbsent(m.id, GlobalKey.new),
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
                              child: ChatMessageBubble(
                                mine: mine,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (replyId != null && replyId != m.id)
                                      ChatQuotePreview(
                                        original: original,
                                        mine: mine,
                                        onJump: original == null ? null : () => _jumpToQuote(replyId),
                                      ),
                                    if (m.kind == 'image' && mediaUrl != null)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.network(
                                          mediaUrl,
                                          width: 210,
                                          cacheWidth: mediaDecodeWidth(context, 210),
                                          fit: BoxFit.cover,
                                        ),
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
                          if (!showDay) {
                            return KeyedSubtree(key: ValueKey(m.id), child: bubble);
                          }
                          return Column(
                            key: ValueKey(m.id),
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
                      Expanded(child: Text('Replying to: ${_quoteLabel(_replyTo!)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                      IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() => _replyTo = null)),
                    ],
                  ),
                ),
              if (_voice.hasVoice)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(_voiceStatus, style: TextStyle(color: c.ink2, fontSize: 12)),
                ),
              if (_voice.error case final message?)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(message, style: TextStyle(color: c.danger, fontSize: 12)),
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  IconButton(
                    onPressed: _voice.hasVoice ? null : _sendPhoto,
                    tooltip: 'Attach photo',
                    icon: const Icon(Icons.photo_outlined),
                  ),
                  IconButton(
                    tooltip: switch (_voice.phase) {
                      ChatVoicePhase.recording => 'Stop and send voice note',
                      ChatVoicePhase.ready => _voice.error != null
                          ? 'Retry voice note' : 'Send voice note',
                      _ => 'Record voice note',
                    },
                    onPressed: switch (_voice.phase) {
                      ChatVoicePhase.idle => _sending || _failedSend != null || !_samePair
                          ? null : _voice.toggle,
                      ChatVoicePhase.recording || ChatVoicePhase.ready => _voice.toggle,
                      _ => null,
                    },
                    icon: Icon(
                      switch (_voice.phase) {
                        ChatVoicePhase.recording => Icons.stop_circle_rounded,
                        ChatVoicePhase.ready => _voice.error != null
                            ? Icons.refresh_rounded : Icons.send_rounded,
                        _ => Icons.mic_none_rounded,
                      },
                      color: _voice.phase == ChatVoicePhase.recording ? c.danger : null,
                    ),
                  ),
                  if (_voice.phase == ChatVoicePhase.recording ||
                      _voice.phase == ChatVoicePhase.ready)
                    IconButton(
                      tooltip: 'Discard voice note',
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: _voice.discard,
                    ),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      readOnly: _voice.hasVoice,
                      onChanged: (v) {
                        widget.appState.socket?.emit('chat:typing', {'typing': v.isNotEmpty});
                        _typingTimer?.cancel();
                        _typingTimer = Timer(const Duration(seconds: 2), () => widget.appState.socket?.emit('chat:typing', {'typing': false}));
                      },
                      decoration: InputDecoration(
                        hintText: 'Message...',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  PairzeeAccentIconButton(
                    tooltip: 'Send message',
                    onPressed: () {
                      if (_voice.hasVoice || _sending || _failedSend != null || !_samePair) return;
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

