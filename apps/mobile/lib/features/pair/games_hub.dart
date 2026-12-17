import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/push_intent.dart';
import '../../theme/pairzee_artwork.dart';
import '../../theme/pairzee_theme.dart';
import 'chess_piece.dart';
import 'game_score_panel.dart';
import 'pair_surface.dart';

class GamesHub extends StatefulWidget {
  const GamesHub({super.key, required this.appState});
  final AppState appState;

  @override
  State<GamesHub> createState() => _GamesHubState();
}

class _GamesHubState extends State<GamesHub> {
  Map<String, dynamic>? _session;
  Map<String, dynamic>? _invite;
  bool _loaded = false;
  bool _busy = false;
  bool _online = false;
  bool _connecting = false;
  Timer? _connectionDeadline;
  int _eventRevision = 0;
  String? _syncError;
  String? _targetInviteId;
  StreamSubscription? _s1, _s2, _s3, _s4;

  @override
  void initState() {
    super.initState();
    _online = widget.appState.socketConnected;
    _targetInviteId = widget.appState.focusedGameInviteId;
    widget.appState.addListener(_connectionChanged);
    _s1 = widget.appState.onGameState.listen((value) {
      if (!mounted) return;
      _eventRevision++;
      setState(() {
        _loaded = true;
        _syncError = null;
        _session = value;
        _invite = null;
      });
    });
    _s2 = widget.appState.onGameClosed.listen((_) {
      if (!mounted) return;
      _eventRevision++;
      setState(() => _session = null);
    });
    _s3 = widget.appState.onGameInvite.listen((value) {
      if (!mounted) return;
      _eventRevision++;
      setState(() {
        _loaded = true;
        _syncError = null;
        _session = null;
        _invite = value;
      });
    });
    _s4 = widget.appState.onGameInviteResolved.listen((_) {
      if (!mounted) return;
      _eventRevision++;
      setState(() {
        _loaded = true;
        _syncError = null;
        _invite = null;
      });
    });
    if (_online) {
      unawaited(_sync());
    } else {
      _startConnectionWait();
    }
  }

  // connectSocket starts the handshake; its Future completing does not mean
  // the transport is connected. Observe AppState and cap the visible wait.
  void _startConnectionWait() {
    _connectionDeadline?.cancel();
    _connecting = true;
    _connectionDeadline = Timer(const Duration(seconds: 12), () {
      if (mounted && !_online) setState(() => _connecting = false);
    });
    unawaited(_requestConnection());
  }

  Future<void> _requestConnection() async {
    try {
      await widget.appState.connectSocket();
    } catch (_) {
      // A rejected attempt may be followed by automatic transport retries.
      // Keep the same bounded wait, without resetting its deadline.
    }
  }

  void _connectionChanged() {
    final online = widget.appState.socketConnected;
    if (!mounted) return;
    final targetInviteId = widget.appState.focusedGameInviteId;
    if (targetInviteId != _targetInviteId) {
      setState(() => _targetInviteId = targetInviteId);
      if (online && _online && targetInviteId != null) unawaited(_sync());
    }
    if (online == _online) return;
    _eventRevision++;
    _connectionDeadline?.cancel();
    setState(() {
      _online = online;
      _connecting = false;
      _loaded = false;
      _syncError = null;
      _busy = false;
    });
    if (online) {
      unawaited(_sync());
    } else {
      _startConnectionWait();
    }
  }

  @override
  void dispose() {
    _connectionDeadline?.cancel();
    widget.appState.removeListener(_connectionChanged);
    _s1?.cancel();
    _s2?.cancel();
    _s3?.cancel();
    _s4?.cancel();
    super.dispose();
  }

  Future<Map<dynamic, dynamic>> _ack(String event, [Object? data]) async {
    final socket = widget.appState.socket;
    if (socket == null || !socket.connected) {
      return {'ok': false, 'error': 'Live connection lost. Reconnect and try again.'};
    }
    final result = Completer<Map<dynamic, dynamic>>();
    socket.emitWithAck(event, data, ack: (reply) {
      if (result.isCompleted) return;
      result.complete(reply is Map ? reply : {'ok': false, 'error': 'No response from Pair Space.'});
    });
    return result.future.timeout(const Duration(seconds: 6), onTimeout: () {
      return {'ok': false, 'error': 'Pair Space did not respond. Try again.'};
    });
  }

  Future<void> _sync({bool showLoading = true}) async {
    if (!_online) return;
    final revision = _eventRevision;
    if (showLoading && mounted) setState(() { _loaded = false; _syncError = null; });
    final result = await _ack('game:sync');
    if (!mounted || revision != _eventRevision) return;
    setState(() {
      _loaded = true;
      if (result['ok'] == true) {
        final data = result['data'] as Map?;
        _session = (data?['session'] as Map?)?.cast<String, dynamic>();
        _invite = (data?['invite'] as Map?)?.cast<String, dynamic>();
        _syncError = null;
      } else {
        _syncError = result['error']?.toString() ?? 'Could not load the game.';
      }
    });
  }

  Future<void> _action(String event, [Object? data]) async {
    if (_busy || !_online || _syncError != null) return;
    setState(() => _busy = true);
    final result = await _ack(event, data);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result['ok'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result['error']?.toString() ?? 'Try again.'),
      ));
    }
    // Read authoritative state for accepted invites, moves, and uncertain timeouts.
    if (_online) unawaited(_sync(showLoading: false));
  }

  void _sendInvite(String gameId) => unawaited(_action('game:invite', {'game': gameId}));
  void _respondInvite(bool accept) {
    final inviteId = _invite?['inviteId'];
    final focus = _targetInviteId;
    if (focus != null &&
        !PushIntent.isActiveGameInvite(focus, _invite, widget.appState.user!.id)) {
      return;
    }
    // Old servers without an ID remain compatible for manually opened games.
    widget.appState.setPairSubTab(0);
    unawaited(_action('game:respond', {
      'accept': accept,
      if (inviteId is String) 'inviteId': inviteId,
    }));
  }
  void _move(Map<String, dynamic> move) => unawaited(_action('game:move', {'move': move}));

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final meId = widget.appState.user!.id;
    final partnerName = widget.appState.pair?.partner.name.split(' ').first ?? 'Partner';

    if (_connecting) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: PairzeeDotLoader(label: 'Connecting to Live Games'),
        ),
      );
    }
    if (!_online || _syncError != null) {
      return LiquidGlassCard(
        strong: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 32),
            const SizedBox(height: 8),
            Text(!_online ? 'Live games are disconnected' : 'Could not restore the game',
              textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(_syncError ?? 'Your pair can still be active while the game connection is down.',
              textAlign: TextAlign.center),
            const SizedBox(height: 12),
            PairzeeGradientButton(label: 'Try again', onPressed: () async {
              if (_online) {
                await _sync();
              } else {
                setState(_startConnectionWait);
              }
            }),
          ],
        ),
      );
    }
    if (!_loaded) {
      return const Center(child: Padding(padding: EdgeInsets.all(32), child: PairzeeDotLoader(label: 'Loading games')));
    }

    if (_targetInviteId case final target?) {
      if (!PushIntent.isActiveGameInvite(target, _invite, meId)) {
        return LiquidGlassCard(
          child: Column(
            children: [
              const Text('This game invite is no longer available.'),
              TextButton(
                onPressed: () => widget.appState.setPairSubTab(0),
                child: const Text('Back to Games'),
              ),
            ],
          ),
        );
      }
    }

    if (_session != null) {
      final type = (_session!['type'] as String?) ?? 'tictactoe';
      final players = (_session!['players'] as List?)?.map((e) => '$e').toList() ?? [meId, ''];
      final meIdx = math.max(0, players.indexOf(meId));
      final state = (_session!['state'] as Map<String, dynamic>?) ?? {};
      final status = (_session!['status'] as String?) ?? 'playing';
      final winner = state['winner'];
      final draw = state['draw'] == true;
      final over = status == 'over' || winner != null || draw;
      final meta = pairzeeGameMeta(type);

      String statusLabel;
      if (over) {
        statusLabel = draw ? 'Draw game!' : (winner == meIdx ? 'You won!' : '$partnerName won!');
      } else {
        final turn = type == 'chess' ? (state['turn'] == 'w' ? 0 : 1) : state['turn'];
        statusLabel = type == 'pong'
            ? (state['phase'] == 'countdown' ? 'Get ready...' : 'Rally!')
            : (turn == meIdx ? 'Your turn' : "$partnerName's turn");
      }

      return LiquidGlassCard(
        strong: true,
        child: Column(
          children: [
            PairFocalGlass(
              scene: PairGlassScene.arcade,
              radius: 17,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: Text(meta?.label ?? 'Game', style: Theme.of(context).textTheme.titleLarge)),
                const SizedBox(width: 8),
                Flexible(child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    gradient: c.quietGlassGrad,
                  ),
                  child: Text(statusLabel, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: c.isDark ? (over ? c.ok : c.tide) : c.ink), maxLines: 2, overflow: TextOverflow.ellipsis),
                )),
              ],
            ),
            ),
            const SizedBox(height: 14),
            PairzeeGameBoard(
              type: type,
              state: state,
              me: meIdx,
              partnerName: partnerName,
              round: (_session!['round'] as int?) ?? 1,
              series: _session!['series'] as Map?,
              onMove: _move,
              onPongInput: (dir) => widget.appState.socket?.emit('pong:input', {'dir': dir}),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (over) ...[
                  Expanded(
                    child: PairzeeGradientButton(
                      height: 44,
                      label: 'Rematch',
                      onPressed: () => _action('game:rematch'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      widget.appState.socket?.emit('game:quit');
                      // The server acknowledges closure with a game:closed event.
                    },
                    child: Text(over ? 'Back to games' : 'End game'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final invitedGame =
        pairzeeGameMeta(_invite?['game'])?.label ?? 'a game';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PairActivityHeading(
          icon: Icons.sports_esports_outlined,
          title: 'Play Together',
          scene: PairGlassScene.arcade,
          subtitle: 'Pick a game and invite your pair.',
        ),
        const SizedBox(height: 14),
        if (_invite != null)
          LiquidGlassCard(
            strong: true,
            margin: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _invite!['by'] == meId
                      ? 'Waiting for $partnerName to accept $invitedGame...'
                      : '$partnerName invited you to play $invitedGame!',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (_invite!['by'] != meId) ...[
                      Expanded(
                        child: PairzeeGradientButton(height: 40, label: 'Accept', onPressed: () => _respondInvite(true)),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _respondInvite(false),
                        child: Text(_invite!['by'] == meId ? 'Cancel invite' : 'Decline'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        LayoutBuilder(builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final columns = scale > 1.28 || constraints.maxWidth < 268
              ? 1
              : constraints.maxWidth >= 560
                  ? 3
                  : 2;
          final cardWidth = (constraints.maxWidth - (columns - 1) * 10) / columns;
          final artworkHeight = ((cardWidth - 20) * .66).clamp(65.0, 122.0);
          return GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: kGames.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: artworkHeight + 138 +
                  (scale - 1).clamp(0.0, 2.0) * 132,
            ),
            itemBuilder: (_, i) {
              final g = kGames[i];
              return LiquidGlassCard(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                radius: 21,
                showShadow: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PairzeeArtwork(
                      key: ValueKey('game-cover-${g.id}'),
                      asset: g.coverAsset,
                      height: artworkHeight,
                      radius: 14,
                      fallback: _arcadeIcon(g.id),
                    ),
                    const SizedBox(height: 8),
                    Text(g.label, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Expanded(child: Text(g.blurb, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall)),
                    const SizedBox(height: 4),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 42),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: _invite != null || _busy ? null : () => _sendInvite(g.id),
                      child: Text('Invite', semanticsLabel: 'Invite to ${g.label}'),
                    ),
                  ],
                ),
              );
            },
          );
        }),
      ],
    );
  }
}

IconData _arcadeIcon(String game) => switch (game) {
  'tictactoe' => Icons.tag_rounded,
  'connect4' => Icons.grid_view_rounded,
  'chess' => Icons.workspace_premium_outlined,
  'pong' => Icons.sports_tennis_rounded,
  'reversi' => Icons.flip_camera_android_outlined,
  'checkers' => Icons.dashboard_outlined,
  'dots' => Icons.more_horiz_rounded,
  'mancala' => Icons.grain_rounded,
  'battleship' => Icons.directions_boat_outlined,
  _ => Icons.sports_esports_outlined,
};

class PairzeeGameBoard extends StatelessWidget {
  const PairzeeGameBoard({
    super.key,
    required this.type,
    required this.state,
    required this.me,
    required this.onMove,
    required this.onPongInput,
    this.partnerName = 'Partner',
    this.round = 1,
    this.series,
  });

  final String type;
  final Map<String, dynamic> state;
  final int me;
  final String partnerName;
  final int round;
  final Map? series;
  final void Function(Map<String, dynamic> move) onMove;
  final void Function(int dir) onPongInput;

  @override
  Widget build(BuildContext context) {
    final board = switch (type) {
      'tictactoe' => _TicTacToeView(state: state, me: me, onMove: onMove),
      'connect4' => _Connect4View(state: state, me: me, onMove: onMove),
      'chess' => _ChessView(state: state, me: me, onMove: onMove),
      'pong' => _PongView(state: state, me: me, onInput: onPongInput),
      'reversi' => _ReversiView(state: state, me: me, onMove: onMove),
      'checkers' => _CheckersView(state: state, me: me, onMove: onMove),
      'dots' => _DotsView(state: state, me: me, onMove: onMove),
      'mancala' => _MancalaView(state: state, me: me, onMove: onMove),
      'battleship' => _BattleshipView(state: state, me: me, onMove: onMove),
      _ => null,
    };
    if (board == null) return Text('Unsupported game: $type');
    final c = PairzeeColors.of(context);
    return Column(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: c.isDark ? c.bg : c.glass2,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: c.edge),
          ),
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: KeyedSubtree(key: const ValueKey('game-play-area'), child: board),
          ),
        ),
        const SizedBox(height: 12),
        GameScorePanel(
          type: type, state: state, me: me, partnerName: partnerName,
          round: round, series: series,
        ),
      ],
    );
  }
}

class _TicTacToeView extends StatelessWidget {
  const _TicTacToeView({required this.state, required this.me, required this.onMove});
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic>) onMove;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final board = (state['board'] as List?) ?? List.filled(9, 0);
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;

    return SizedBox(
      width: 260,
      height: 260,
      child: GridView.builder(
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 9,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8),
        itemBuilder: (_, i) {
          final v = board[i];
          final latest = state['lastMove'] == i;
          return GestureDetector(
            key: ValueKey('ttt-$i'),
            onTap: myTurn && v == 0 ? () => onMove({'cell': i}) : null,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: c.glass2,
                border: Border.all(color: latest ? c.cross : c.edge, width: latest ? 2 : 1),
              ),
              child: Center(
                child: Text(
                  v == 1 ? 'X' : (v == 2 ? 'O' : ''),
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    color: v == 1 ? c.tide : c.ember,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Connect4View extends StatelessWidget {
  const _Connect4View({required this.state, required this.me, required this.onMove});
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic>) onMove;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final board = (state['board'] as List?) ?? List.filled(42, 0);
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;

    return AspectRatio(
      aspectRatio: 7 / 6,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: c.isDark ? const Color(0xFF40386A) : null, gradient: c.isDark ? null : c.brandGrad, border: Border.all(color: c.edge)),
        child: GridView.builder(
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 42,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, crossAxisSpacing: 5, mainAxisSpacing: 5),
          itemBuilder: (_, idx) {
            final col = idx % 7;
            final v = board[idx];
            final latest = state['lastMove'] == idx;
            return GestureDetector(
              key: ValueKey('connect4-$idx'),
              onTap: myTurn && board[col] == 0 ? () => onMove({'col': col}) : null,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: v == 1 ? c.tide : (v == 2 ? c.ember : (c.isDark ? const Color(0xFF201B3A) : c.glassSolid)),
                  border: latest
                      ? Border.all(color: c.isDark ? Colors.white : c.activePillInk, width: 2)
                      : (v == 0 && c.isDark ? Border.all(color: const Color(0xFF615884)) : null),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ChessView extends StatefulWidget {
  const _ChessView({required this.state, required this.me, required this.onMove});
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic>) onMove;

  @override
  State<_ChessView> createState() => _ChessViewState();
}

class _ChessViewState extends State<_ChessView> {
  String? _selected;

  @override
  void didUpdateWidget(covariant _ChessView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.me != widget.me ||
        oldWidget.state['fen'] != widget.state['fen'] ||
        oldWidget.state['turn'] != widget.state['turn']) {
      _selected = null;
    }
  }

  Map<String, String> _parseFen(String fen) {
    final out = <String, String>{};
    final rows = fen.split(' ').first.split('/');
    for (var r = 0; r < rows.length && r < 8; r++) {
      var c = 0;
      for (final ch in rows[r].split('')) {
        final d = int.tryParse(ch);
        if (d != null) {
          c += d;
        } else {
          final isWhite = ch.toUpperCase() == ch;
          final sq = '${String.fromCharCode(97 + c)}${8 - r}';
          out[sq] = '${isWhite ? 'w' : 'b'}${ch.toLowerCase()}';
          c++;
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final fen = (widget.state['fen'] as String?) ?? '8/8/8/8/8/8/8/8 w - - 0 1';
    final pieces = _parseFen(fen);
    final myColor = widget.me == 0 ? 'w' : 'b';
    final myTurn = widget.state['turn'] == myColor && widget.state['winner'] == null && widget.state['draw'] != true;

    final legal = (widget.state['legal'] as Map?) ?? const {};
    final selected = myTurn ? _selected : null;
    final targets = ((legal[selected] as List?) ?? const []).whereType<String>().toSet();
    final last = widget.state['lastMove'] as Map?;
    // A legal pawn move to an empty square on another file is en passant.
    bool isCapture(String sq) => pieces[sq] != null ||
        (selected != null && pieces[selected]?.endsWith('p') == true && selected[0] != sq[0]);
    final selectedName = ChessPiece.names[pieces[selected]?.substring(1)] ?? 'piece';
    final hint = selected == null
        ? (myTurn ? 'Tap a piece to see legal moves' : 'Wait for your turn')
        : targets.isEmpty
            ? 'No legal moves for this $selectedName'
            : '${targets.length} legal ${targets.length == 1 ? 'move' : 'moves'}'
                '${targets.any(isCapture) ? ' · Ring marks a capture' : ''}';
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: GridView.builder(
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 64,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
            itemBuilder: (_, idx) {
              final vr = idx ~/ 8;
              final vc = idx % 8;
              final r = widget.me == 1 ? 7 - vr : vr;
              final cIdx = widget.me == 1 ? 7 - vc : vc;
              final sq = '${String.fromCharCode(97 + cIdx)}${8 - r}';
              final piece = pieces[sq];
              final kind = piece?.substring(1);
              final white = piece?.startsWith('w') == true;
              final dark = (r + cIdx) % 2 == 1;
              final isSel = selected == sq;
              final canSelect = myTurn && piece?.startsWith(myColor) == true;
              final isTarget = targets.contains(sq);
              final capture = isTarget && isCapture(sq);
              final lastSquare = last?['from'] == sq || last?['to'] == sq;
              final base = dark ? const Color(0xFF6B598B) : const Color(0xFFCFC1E5);
              final background = isSel ? const Color(0xFFDDABF0) :
                  lastSquare ? Color.alphaBlend(c.cross.withValues(alpha: 0.27), base) : base;
              final mark = dark ? const Color(0xFFFFE8F8) : const Color(0xFF43264F);
              final over = widget.state['winner'] != null || widget.state['draw'] == true;

              Future<void> tap() async {
                if (canSelect) {
                  setState(() => _selected = isSel ? null : sq);
                  return;
                }
                if (!isTarget || selected == null) {
                  setState(() => _selected = null);
                  return;
                }
                final moving = pieces[selected];
                String? promotion;
                if (moving?.endsWith('p') == true && (sq.endsWith('8') || sq.endsWith('1'))) {
                  promotion = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Promote pawn'),
                      content: Wrap(
                        alignment: WrapAlignment.center,
                        children: ['q', 'r', 'b', 'n'].map((p) => TextButton(
                          onPressed: () => Navigator.pop(ctx, p),
                          child: Text(ChessPiece.names[p]!),
                        )).toList(),
                      ),
                    ),
                  );
                  if (!mounted || promotion == null || widget.state['fen'] != fen || _selected != selected) return;
                }
                widget.onMove({'from': selected, 'to': sq, if (promotion != null) 'promotion': promotion});
                setState(() => _selected = null);
              }

              return Semantics(
                label: '$sq${kind == null ? '' : ', ${white ? 'white' : 'black'} ${ChessPiece.names[kind]}'}'
                    '${isTarget ? (capture ? ', legal capture' : ', legal move') : ''}',
                selected: canSelect ? isSel : null,
                onTap: canSelect || isTarget ? tap : null,
                child: GestureDetector(
                  key: ValueKey('chess-$sq'),
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: !over && (canSelect || isTarget || selected != null) ? tap : null,
                  child: ColoredBox(
                    color: background,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (isSel) DecoratedBox(decoration: BoxDecoration(
                          border: Border.all(color: const Color(0xFF43264F), width: 2),
                        )),
                        if (kind != null && ChessPiece.names.containsKey(kind))
                          Center(child: ChessPiece(kind: kind, white: white)),
                        if (isTarget)
                          Center(
                            child: FractionallySizedBox(
                              widthFactor: capture ? 0.88 : 0.28,
                              heightFactor: capture ? 0.88 : 0.28,
                              child: DecoratedBox(
                                key: ValueKey('chess-${capture ? 'capture' : 'hint'}-$sq'),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: capture ? null : mark,
                                  border: capture ? Border.all(color: mark, width: 2.4) : null,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (widget.state['winner'] == null && widget.state['draw'] != true) ...[
          const SizedBox(height: 8),
          Semantics(liveRegion: true, child: Text(hint,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c.ink2),
          )),
        ],
      ],
    );
  }
}

class _PongView extends StatelessWidget {
  const _PongView({required this.state, required this.me, required this.onInput});
  final Map<String, dynamic> state;
  final int me;
  final void Function(int dir) onInput;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final paddles = (state['p'] as List?) ?? [250, 250];
    final ball = (state['ball'] as Map<String, dynamic>?) ?? {'x': 400, 'y': 250};

    return Column(
      children: [
        Text('You control the ${me == 0 ? 'left' : 'right'} paddle'),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 8 / 5,
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: const Color(0xAA080716), border: Border.all(color: c.edge)),
            child: CustomPaint(
              painter: _PongPainter(
                p0: (paddles[0] as num).toDouble() / 500,
                p1: (paddles[1] as num).toDouble() / 500,
                bx: (ball['x'] as num).toDouble() / 800,
                by: (ball['y'] as num).toDouble() / 500,
                tide: c.tide,
                ember: c.ember,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                key: const ValueKey('pong-up'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => onInput(-1),
                onTapUp: (_) => onInput(0),
                onTapCancel: () => onInput(0),
                child: LiquidGlassCard(radius: 16, padding: const EdgeInsets.symmetric(vertical: 14), child: const Center(child: Icon(Icons.keyboard_arrow_up_rounded))),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTapDown: (_) => onInput(1),
                onTapUp: (_) => onInput(0),
                onTapCancel: () => onInput(0),
                child: LiquidGlassCard(radius: 16, padding: const EdgeInsets.symmetric(vertical: 14), child: const Center(child: Icon(Icons.keyboard_arrow_down_rounded))),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PongPainter extends CustomPainter {
  _PongPainter({required this.p0, required this.p1, required this.bx, required this.by, required this.tide, required this.ember});
  final double p0;
  final double p1;
  final double bx;
  final double by;
  final Color tide;
  final Color ember;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = Paint()..color = Colors.white24..strokeWidth = 2;
    for (double y = 8; y < size.height; y += 16) {
      canvas.drawLine(Offset(size.width / 2, y), Offset(size.width / 2, y + 8), mid);
    }
    final pw = size.width * (12 / 800);
    final ph = size.height * (90 / 500);
    final inset = size.width * (30 / 800);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(inset, p0 * size.height), width: pw, height: ph), const Radius.circular(4)),
      Paint()..color = tide,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(size.width - inset, p1 * size.height), width: pw, height: ph), const Radius.circular(4)),
      Paint()..color = ember,
    );
    canvas.drawCircle(Offset(bx * size.width, by * size.height), 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PongPainter old) => old.p0 != p0 || old.p1 != p1 || old.bx != bx || old.by != by || old.tide != tide || old.ember != ember;
}

class _ReversiView extends StatelessWidget {
  const _ReversiView({required this.state, required this.me, required this.onMove});
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic>) onMove;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final board = (state['board'] as List?) ?? List.filled(64, null);
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;

    final moves = (state['legalCells'] as List?) ?? const [];
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: const Color(0xCC144D3C)),
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 64,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8, crossAxisSpacing: 3, mainAxisSpacing: 3),
              itemBuilder: (_, i) {
                final v = board[i];
                return GestureDetector(
                  key: ValueKey('reversi-$i'),
                  onTap: myTurn && v == null && (state['legalCells'] == null || moves.contains(i)) ? () => onMove({'cell': i}) : null,
                  child: Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: const Color(0x991A644E),
                      border: state['lastMove'] == i ? Border.all(color: Colors.white, width: 2) : null),
                    child: v == null
                        ? (myTurn && moves.contains(i) ? const Center(child: Icon(Icons.circle, size: 8, color: Colors.white70)) : null)
                        : Center(
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: v == 0 ? c.tide : c.ember),
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _CheckersView extends StatefulWidget {
  const _CheckersView({required this.state, required this.me, required this.onMove});
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic>) onMove;

  @override
  State<_CheckersView> createState() => _CheckersViewState();
}

class _CheckersViewState extends State<_CheckersView> {
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final board = (widget.state['board'] as List?) ?? List.filled(64, null);
    final chainAt = widget.state['chainAt'] as int?;
    final myTurn = widget.state['turn'] == widget.me && widget.state['winner'] == null && widget.state['draw'] != true;
    final activeFrom = chainAt ?? _sel;
    final legal = (widget.state['legalMoves'] as List?)?.whereType<Map>().toList();
    final last = widget.state['lastMove'] as List?;

    return AspectRatio(
      aspectRatio: 1,
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 64,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
        itemBuilder: (_, vIdx) {
          final vr = vIdx ~/ 8;
          final vc = vIdx % 8;
          final r = widget.me == 1 ? 7 - vr : vr;
          final cIdx = widget.me == 1 ? 7 - vc : vc;
          final idx = r * 8 + cIdx;
          final dark = (r + cIdx) % 2 == 1;
          final piece = board[idx] as Map<String, dynamic>?;
          final isSel = activeFrom == idx;

          final validSource = piece?['p'] == widget.me && (legal?.any((m) => m['from'] == idx) ?? true);
          final validTarget = activeFrom != null && piece == null &&
              (legal?.any((m) => m['from'] == activeFrom && m['to'] == idx) ?? true);
          final highlighted = last?.contains(idx) ?? false;
          return GestureDetector(
            key: ValueKey('checkers-$idx'),
            onTap: !dark || !myTurn
                ? null
                : () {
                    if (validTarget) {
                      widget.onMove({'from': activeFrom, 'to': idx});
                      setState(() => _sel = null);
                    } else if (chainAt == null && validSource) {
                      setState(() => _sel = _sel == idx ? null : idx);
                    } else if (chainAt == null) {
                      setState(() => _sel = null);
                    }
                  },
            child: Container(
              color: isSel || highlighted ? c.cross.withValues(alpha: 0.45) : (dark ? const Color(0xFF211E40) : const Color(0x38FFFFFF)),
              child: piece == null
                  ? (myTurn && validTarget ? Center(child: Icon(Icons.circle, size: 8, color: c.tide)) : null)
                  : Center(
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: piece['p'] == 0 ? c.tide : c.ember,
                        ),
                        child: piece['k'] == true ? const Center(child: Text('♛', style: TextStyle(fontSize: 14, color: Colors.white))) : null,
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _DotsView extends StatelessWidget {
  const _DotsView({required this.state, required this.me, required this.onMove});
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic>) onMove;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final h = (state['h'] as List?) ?? List.filled(20, false);
    final v = (state['v'] as List?) ?? List.filled(20, false);
    final boxes = (state['boxes'] as List?) ?? List.filled(16, null);
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;

    final last = state['lastEdge'] as Map?;
    return Column(
      children: [
        SizedBox(
          width: 270,
          height: 270,
          child: Column(
            children: List.generate(9, (gr) {
              final isDotRow = gr % 2 == 0;
              final r = gr ~/ 2;
              return Expanded(
                flex: isDotRow ? 1 : 3,
                child: Row(
                  children: List.generate(9, (gc) {
                    final isDotCol = gc % 2 == 0;
                    final cIdx = gc ~/ 2;
                    if (isDotRow && isDotCol) {
                      return Expanded(
                        flex: 1,
                        child: Center(child: Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: c.ink))),
                      );
                    }
                    if (isDotRow && !isDotCol) {
                      final idx = r * 4 + cIdx;
                      final drawn = h[idx] == true;
                      return Expanded(
                        flex: 3,
                        child: GestureDetector(
                          key: ValueKey('dots-h-$idx'),
                          behavior: HitTestBehavior.opaque,
                          onTap: myTurn && !drawn ? () => onMove({'kind': 'h', 'idx': idx}) : null,
                          child: Center(
                            child: Container(
                              height: 6,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: drawn ? (last?['kind'] == 'h' && last?['idx'] == idx ? c.cross : c.ink) : c.glass2),
                            ),
                          ),
                        ),
                      );
                    }
                    if (!isDotRow && isDotCol) {
                      final idx = r * 5 + cIdx;
                      final drawn = v[idx] == true;
                      return Expanded(
                        flex: 1,
                        child: GestureDetector(
                          key: ValueKey('dots-v-$idx'),
                          behavior: HitTestBehavior.opaque,
                          onTap: myTurn && !drawn ? () => onMove({'kind': 'v', 'idx': idx}) : null,
                          child: Center(
                            child: Container(
                              width: 6,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: drawn ? (last?['kind'] == 'v' && last?['idx'] == idx ? c.cross : c.ink) : c.glass2),
                            ),
                          ),
                        ),
                      );
                    }
                    final owner = boxes[r * 4 + cIdx];
                    return Expanded(
                      flex: 3,
                      child: Container(
                        margin: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          color: owner == 0 ? c.tide.withValues(alpha: 0.35) : (owner == 1 ? c.ember.withValues(alpha: 0.35) : Colors.transparent),
                        ),
                        child: owner == null ? null : Center(child: Text(owner == 0 ? '◆' : '●', style: TextStyle(color: owner == 0 ? c.tide : c.ember))),
                      ),
                    );
                  }),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _MancalaView extends StatelessWidget {
  const _MancalaView({required this.state, required this.me, required this.onMove});
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic>) onMove;

  @override
  Widget build(BuildContext context) {
    final pits = (state['pits'] as List?) ?? [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0];
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;
    final bottom = me == 0 ? [0, 1, 2, 3, 4, 5] : [7, 8, 9, 10, 11, 12];
    final top = me == 0 ? [12, 11, 10, 9, 8, 7] : [5, 4, 3, 2, 1, 0];

    return Column(
      children: [
        Text('Partner’s pits', style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 4),
        Row(children: top.map((i) => Expanded(child: _PitBox(
          count: (pits[i] as num).toInt(), canTap: false, onTap: null,
          highlight: state['lastPit'] == i,
        ))).toList()),
        const SizedBox(height: 6),
        Row(children: bottom.map((i) {
          final stones = (pits[i] as num).toInt();
          return Expanded(child: _PitBox(
            key: ValueKey('mancala-$i'),
            count: stones, canTap: myTurn && stones > 0, onTap: () => onMove({'pit': i}),
            highlight: state['lastPit'] == i,
          ));
        }).toList()),
        const SizedBox(height: 4),
        Text('Your pits', style: Theme.of(context).textTheme.labelMedium),
        if (state['lastEvent'] == 'extra') const Padding(
          padding: EdgeInsets.only(top: 8), child: Text('Extra turn'),
        ),
      ],
    );
  }
}

class _PitBox extends StatelessWidget {
  const _PitBox({super.key, required this.count, required this.canTap, required this.onTap, required this.highlight});
  final int count;
  final bool canTap;
  final bool highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return GestureDetector(
      onTap: canTap ? onTap : null,
      child: Container(
        height: 52,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: highlight ? c.cross.withValues(alpha: 0.25) : c.glass2,
          border: Border.all(color: canTap || highlight ? c.cross : c.edge),
        ),
        child: Center(child: Text('$count', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
      ),
    );
  }
}

class _BattleshipView extends StatelessWidget {
  const _BattleshipView({required this.state, required this.me, required this.onMove});
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic>) onMove;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final boards = (state['boards'] as List?) ?? [];
    if (boards.length < 2) return const SizedBox.shrink();
    final oppIdx = me == 0 ? 1 : 0;
    final oppBoard = boards[oppIdx] as Map<String, dynamic>;
    final myBoard = boards[me] as Map<String, dynamic>;

    final oppShots = Set<int>.from(((oppBoard['shots'] as List?) ?? []).map((e) => (e as num).toInt()));
    final oppHits = Set<int>.from(((oppBoard['hits'] as List?) ?? []).map((e) => (e as num).toInt()));
    final myShips = <int>{};
    for (final s in (myBoard['ships'] as List? ?? [])) {
      for (final cell in ((s as Map)['cells'] as List? ?? [])) {
        myShips.add((cell as num).toInt());
      }
    }
    final myHits = Set<int>.from(((myBoard['hits'] as List?) ?? []).map((e) => (e as num).toInt()));
    final myShots = Set<int>.from((myBoard['shots'] as List?) ?? const []);
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;
    final last = state['lastShot'] as Map?;
    final lastByMe = last?['by'] == me;

    return Column(
      children: [
        const Text('Enemy Waters (tap to fire)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 6),
        AspectRatio(
          aspectRatio: 1,
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 49,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, crossAxisSpacing: 3, mainAxisSpacing: 3),
            itemBuilder: (_, idx) {
              final hit = oppHits.contains(idx);
              final shot = oppShots.contains(idx);
              return GestureDetector(
                key: ValueKey('battleship-$idx'),
                onTap: myTurn && !shot ? () => onMove({'cell': idx}) : null,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: hit ? c.ember.withValues(alpha: 0.65) : (shot ? c.glass : c.tide.withValues(alpha: 0.16)),
                    border: Border.all(color: lastByMe && last?['cell'] == idx ? c.ink : c.edge),
                  ),
                  child: Center(child: Text(hit ? '✕' : (shot ? '•' : ''), style: const TextStyle(fontWeight: FontWeight.w800))),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        if (last != null) Text('Last shot: ${last['result']}'),
        Text('Your fleet', style: TextStyle(fontSize: 12, color: c.ink3)),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 170),
          child: AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7, crossAxisSpacing: 2, mainAxisSpacing: 2,
              ),
              itemCount: 49,
              itemBuilder: (_, i) => DecoratedBox(
                decoration: BoxDecoration(
                  color: myHits.contains(i) ? c.ember : (myShips.contains(i) ? c.tide : c.glass2),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Center(child: Text(myHits.contains(i) ? 'X' : (myShots.contains(i) ? '•' : ''),
                  style: const TextStyle(fontSize: 11))),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

