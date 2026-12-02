import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';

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
  StreamSubscription? _s1;
  StreamSubscription? _s2;
  StreamSubscription? _s3;
  StreamSubscription? _s4;

  @override
  void initState() {
    super.initState();
    _sync();
    _s1 = widget.appState.onGameState.listen((s) {
      if (mounted) {
        setState(() {
          _session = s;
          _invite = null;
        });
      }
    });
    _s2 = widget.appState.onGameClosed.listen((_) {
      if (mounted) setState(() => _session = null);
    });
    _s3 = widget.appState.onGameInvite.listen((inv) {
      if (mounted) setState(() => _invite = inv);
    });
    _s4 = widget.appState.onGameInviteResolved.listen((_) {
      if (mounted) setState(() => _invite = null);
    });
  }

  @override
  void dispose() {
    _s1?.cancel();
    _s2?.cancel();
    _s3?.cancel();
    _s4?.cancel();
    super.dispose();
  }

  void _sync() {
    final sock = widget.appState.socket;
    if (sock == null) {
      setState(() => _loaded = true);
      return;
    }
    sock.emitWithAck('game:sync', null, ack: (resp) {
      if (!mounted) return;
      if (resp is Map && resp['ok'] == true) {
        final data = resp['data'] as Map<String, dynamic>?;
        setState(() {
          _session = data?['session'] as Map<String, dynamic>?;
          _invite = data?['invite'] as Map<String, dynamic>?;
          _loaded = true;
        });
      } else {
        setState(() => _loaded = true);
      }
    });
  }

  void _sendInvite(String gameId) {
    final sock = widget.appState.socket;
    if (sock == null || _busy) return;
    setState(() => _busy = true);
    sock.emitWithAck('game:invite', {'game': gameId}, ack: (resp) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (resp is Map && resp['ok'] == true) {
        setState(() => _invite = {'game': gameId, 'by': widget.appState.user!.id});
      } else if (resp is Map && resp['error'] != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${resp['error']}')));
      }
    });
  }

  void _respondInvite(bool accept) {
    widget.appState.socket?.emitWithAck('game:respond', {'accept': accept}, ack: (_) {
      if (mounted && !accept) setState(() => _invite = null);
    });
  }

  void _move(Map<String, dynamic> move) {
    widget.appState.socket?.emitWithAck('game:move', {'move': move}, ack: (resp) {
      if (resp is Map && resp['ok'] == false && mounted && resp['error'] != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${resp['error']}')));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final meId = widget.appState.user!.id;
    final partnerName = widget.appState.pair?.partner.name.split(' ').first ?? 'Partner';

    if (!_loaded) {
      return const Center(child: Padding(padding: EdgeInsets.all(32), child: PairzeeDotLoader(label: 'Loading games')));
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
      final meta = kGames.where((g) => g.id == type).firstOrNull;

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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${meta?.emoji ?? ''} ${meta?.label ?? type}', style: Theme.of(context).textTheme.titleLarge),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: c.glass2,
                    border: Border.all(color: c.edge),
                  ),
                  child: Text(statusLabel, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: over ? c.ok : c.tide)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _GameBoardRouter(
              type: type,
              state: state,
              me: meIdx,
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
                      onPressed: () => widget.appState.socket?.emitWithAck('game:rematch', null, ack: (_) {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      widget.appState.socket?.emit('game:quit');
                      setState(() => _session = null);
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_invite != null)
          LiquidGlassCard(
            strong: true,
            margin: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _invite!['by'] == meId
                      ? 'Waiting for $partnerName to accept ${_invite!['game']}...'
                      : '$partnerName invited you to play ${_invite!['game']}!',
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
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: kGames.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.92,
          ),
          itemBuilder: (_, i) {
            final g = kGames[i];
            return LiquidGlassCard(
              padding: const EdgeInsets.all(14),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(g.emoji, style: const TextStyle(fontSize: 28)),
                  const SizedBox(height: 8),
                  Text(g.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 4),
                  Expanded(child: Text(g.blurb, style: TextStyle(fontSize: 12, color: c.ink3))),
                  PairzeeGradientButton(
                    height: 36,
                    label: 'Invite',
                    onPressed: _invite != null || _busy ? null : () => _sendInvite(g.id),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _GameBoardRouter extends StatelessWidget {
  const _GameBoardRouter({
    required this.type,
    required this.state,
    required this.me,
    required this.onMove,
    required this.onPongInput,
  });

  final String type;
  final Map<String, dynamic> state;
  final int me;
  final void Function(Map<String, dynamic> move) onMove;
  final void Function(int dir) onPongInput;

  @override
  Widget build(BuildContext context) {
    switch (type) {
      case 'tictactoe':
        return _TicTacToeView(state: state, me: me, onMove: onMove);
      case 'connect4':
        return _Connect4View(state: state, me: me, onMove: onMove);
      case 'chess':
        return _ChessView(state: state, me: me, onMove: onMove);
      case 'pong':
        return _PongView(state: state, me: me, onInput: onPongInput);
      case 'reversi':
        return _ReversiView(state: state, me: me, onMove: onMove);
      case 'checkers':
        return _CheckersView(state: state, me: me, onMove: onMove);
      case 'dots':
        return _DotsView(state: state, me: me, onMove: onMove);
      case 'mancala':
        return _MancalaView(state: state, me: me, onMove: onMove);
      case 'battleship':
        return _BattleshipView(state: state, me: me, onMove: onMove);
      default:
        return Text('Unsupported game: $type');
    }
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
    final board = (state['board'] as List?) ?? List.filled(9, null);
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;

    return SizedBox(
      width: 260,
      height: 260,
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 9,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8),
        itemBuilder: (_, i) {
          final v = board[i];
          return GestureDetector(
            onTap: myTurn && v == null ? () => onMove({'cell': i}) : null,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: c.glass2,
                border: Border.all(color: c.edge),
              ),
              child: Center(
                child: Text(
                  v == 0 ? '✕' : (v == 1 ? '○' : ''),
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    color: v == 0 ? c.tide : c.ember,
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
    final board = (state['board'] as List?) ?? List.filled(42, null);
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;

    return AspectRatio(
      aspectRatio: 7 / 6,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: c.glass2, border: Border.all(color: c.edge)),
        child: GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 42,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, crossAxisSpacing: 5, mainAxisSpacing: 5),
          itemBuilder: (_, idx) {
            final col = idx % 7;
            final v = board[idx];
            return GestureDetector(
              onTap: myTurn ? () => onMove({'col': col}) : null,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: v == 0 ? c.tide : (v == 1 ? c.ember : c.bg.withValues(alpha: 0.45)),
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

  static const _glyphs = {
    'wp': '♙', 'wn': '♘', 'wb': '♗', 'wr': '♖', 'wq': '♕', 'wk': '♔',
    'bp': '♟', 'bn': '♞', 'bb': '♝', 'br': '♜', 'bq': '♛', 'bk': '♚',
  };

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

    return AspectRatio(
      aspectRatio: 1,
      child: GridView.builder(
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
          final dark = (r + cIdx) % 2 == 1;
          final isSel = _selected == sq;

          return GestureDetector(
            onTap: !myTurn
                ? null
                : () async {
                    if (_selected != null && _selected != sq) {
                      final movingPiece = pieces[_selected!];
                      final isPromo = movingPiece != null && movingPiece.endsWith('p') && (sq.endsWith('8') || sq.endsWith('1'));
                      String? promo;
                      if (isPromo) {
                        promo = await showDialog<String>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Promote pawn'),
                            content: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: ['q', 'r', 'b', 'n']
                                  .map((p) => TextButton(onPressed: () => Navigator.pop(ctx, p), child: Text(p.toUpperCase(), style: const TextStyle(fontSize: 20))))
                                  .toList(),
                            ),
                          ),
                        );
                      }
                      widget.onMove({'from': _selected!, 'to': sq, if (promo != null) 'promotion': promo});
                      setState(() => _selected = null);
                    } else if (piece != null && piece.startsWith(myColor)) {
                      setState(() => _selected = isSel ? null : sq);
                    } else {
                      setState(() => _selected = null);
                    }
                  },
            child: Container(
              decoration: BoxDecoration(
                color: isSel
                    ? c.cross.withValues(alpha: 0.48)
                    : (dark ? const Color(0xFF28244D) : const Color(0x45FFFFFF)),
              ),
              child: Center(
                child: piece != null
                    ? Text(
                        _glyphs[piece] ?? '',
                        style: TextStyle(
                          fontSize: 24,
                          color: piece.startsWith('w') ? Colors.white : const Color(0xFF15133A),
                        ),
                      )
                    : null,
              ),
            ),
          );
        },
      ),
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
    final paddles = (state['paddles'] as List?) ?? [0.5, 0.5];
    final ball = (state['ball'] as Map<String, dynamic>?) ?? {'x': 0.5, 'y': 0.5};
    final score = (state['score'] as List?) ?? [0, 0];

    return Column(
      children: [
        Text('${score[0]}  :  ${score[1]}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 8 / 5,
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: const Color(0xAA080716), border: Border.all(color: c.edge)),
            child: CustomPaint(
              painter: _PongPainter(
                p0: (paddles[0] as num).toDouble(),
                p1: (paddles[1] as num).toDouble(),
                bx: (ball['x'] as num).toDouble(),
                by: (ball['y'] as num).toDouble(),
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
    final pw = 8.0;
    final ph = size.height * 0.22;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(16, p0 * size.height), width: pw, height: ph), const Radius.circular(4)),
      Paint()..color = tide,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(size.width - 16, p1 * size.height), width: pw, height: ph), const Radius.circular(4)),
      Paint()..color = ember,
    );
    canvas.drawCircle(Offset(bx * size.width, by * size.height), 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PongPainter old) => old.p0 != p0 || old.p1 != p1 || old.bx != bx || old.by != by;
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
    final counts = (state['counts'] as List?) ?? [2, 2];
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;

    return Column(
      children: [
        Text('Tide ${counts[0]}  •  Ember ${counts[1]}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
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
                  onTap: myTurn && v == null ? () => onMove({'cell': i}) : null,
                  child: Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: const Color(0x991A644E)),
                    child: v == null
                        ? null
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
    final myTurn = widget.state['turn'] == widget.me && widget.state['winner'] == null;
    final activeFrom = chainAt ?? _sel;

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

          return GestureDetector(
            onTap: !dark || !myTurn
                ? null
                : () {
                    if (activeFrom != null && piece == null) {
                      widget.onMove({'from': activeFrom, 'to': idx});
                      setState(() => _sel = null);
                    } else if (chainAt == null && piece != null && piece['p'] == widget.me) {
                      setState(() => _sel = _sel == idx ? null : idx);
                    } else if (chainAt == null) {
                      setState(() => _sel = null);
                    }
                  },
            child: Container(
              color: isSel ? c.cross.withValues(alpha: 0.45) : (dark ? const Color(0xFF211E40) : const Color(0x38FFFFFF)),
              child: piece == null
                  ? null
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
    final scores = (state['scores'] as List?) ?? [0, 0];
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;

    return Column(
      children: [
        Text('◆ Tide ${scores[0]}   •   ● Ember ${scores[1]}', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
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
                          onTap: myTurn && !drawn ? () => onMove({'kind': 'h', 'idx': idx}) : null,
                          child: Center(
                            child: Container(
                              height: 6,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: drawn ? c.ink : c.glass2),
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
                          onTap: myTurn && !drawn ? () => onMove({'kind': 'v', 'idx': idx}) : null,
                          child: Center(
                            child: Container(
                              width: 6,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: drawn ? c.ink : c.glass2),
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
    final c = PairzeeColors.of(context);
    final pits = (state['pits'] as List?) ?? [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0];
    final myTurn = state['turn'] == me && state['winner'] == null && state['draw'] != true;
    final bottom = me == 0 ? [0, 1, 2, 3, 4, 5] : [7, 8, 9, 10, 11, 12];
    final top = me == 0 ? [12, 11, 10, 9, 8, 7] : [5, 4, 3, 2, 1, 0];
    final myStore = me == 0 ? 6 : 13;
    final oppStore = me == 0 ? 13 : 6;

    return Row(
      children: [
        _StoreBox(label: 'Partner', count: (pits[oppStore] as num).toInt(), accent: c.ember),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            children: [
              Row(
                children: top
                    .map((i) => Expanded(child: _PitBox(count: (pits[i] as num).toInt(), canTap: false, onTap: null)))
                    .toList(),
              ),
              const SizedBox(height: 6),
              Row(
                children: bottom.map((i) {
                  final stones = (pits[i] as num).toInt();
                  return Expanded(child: _PitBox(count: stones, canTap: myTurn && stones > 0, onTap: () => onMove({'pit': i})));
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        _StoreBox(label: 'Yours', count: (pits[myStore] as num).toInt(), accent: c.tide),
      ],
    );
  }
}

class _StoreBox extends StatelessWidget {
  const _StoreBox({required this.label, required this.count, required this.accent});
  final String label;
  final int count;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Container(
      width: 48,
      height: 112,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: c.glass2, border: Border.all(color: accent.withValues(alpha: 0.6))),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: TextStyle(fontSize: 10, color: c.ink3)),
          const SizedBox(height: 6),
          Text('$count', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _PitBox extends StatelessWidget {
  const _PitBox({required this.count, required this.canTap, required this.onTap});
  final int count;
  final bool canTap;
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
          color: c.glass2,
          border: Border.all(color: canTap ? c.cross : c.edge),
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
    final myTurn = state['turn'] == me && state['winner'] == null;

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
                onTap: myTurn && !shot ? () => onMove({'cell': idx}) : null,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: hit ? c.ember.withValues(alpha: 0.65) : (shot ? c.glass : c.tide.withValues(alpha: 0.16)),
                    border: Border.all(color: c.edge),
                  ),
                  child: Center(child: Text(hit ? '✕' : (shot ? '•' : ''), style: const TextStyle(fontWeight: FontWeight.w800))),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Text('Your Fleet: ${myShips.length - myHits.length} cells intact', style: TextStyle(fontSize: 12, color: c.ink3)),
      ],
    );
  }
}

