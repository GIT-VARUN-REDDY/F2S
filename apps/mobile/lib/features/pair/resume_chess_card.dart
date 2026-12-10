import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';
import 'pair_surface.dart';

typedef ChessSnapshotLoader = Future<Map<dynamic, dynamic>?> Function(
  AppState app,
);

Future<Map<dynamic, dynamic>?> _readGameSnapshot(AppState app) async {
  final socket = app.socket;
  if (socket == null || !socket.connected) return null;
  final result = Completer<Map<dynamic, dynamic>?>();
  // This read never starts a game, sends an invite, or submits a move.
  socket.emitWithAck('game:sync', null, ack: (reply) {
    if (result.isCompleted) return;
    final data = reply is Map && reply['ok'] == true ? reply['data'] : null;
    final session = data is Map ? data['session'] : null;
    result.complete(session is Map ? session : null);
  });
  return result.future
      .timeout(const Duration(seconds: 6), onTimeout: () => null);
}

class ResumeChessCard extends StatefulWidget {
  const ResumeChessCard({
    super.key,
    required this.appState,
    required this.pairId,
    required this.playerId,
    required this.partnerId,
    required this.onResume,
    this.loadSnapshot = _readGameSnapshot,
  });

  final AppState appState;
  final String pairId;
  final String playerId;
  final String partnerId;
  final VoidCallback onResume;
  final ChessSnapshotLoader loadSnapshot;

  @override
  State<ResumeChessCard> createState() => _ResumeChessCardState();
}

class _ResumeChessCardState extends State<ResumeChessCard> {
  late bool _online;
  int _revision = 0;
  bool? _myTurn;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _online = widget.appState.socketConnected;
    _listen();
  }

  @override
  void didUpdateWidget(covariant ResumeChessCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appState != widget.appState ||
        oldWidget.pairId != widget.pairId ||
        oldWidget.playerId != widget.playerId ||
        oldWidget.partnerId != widget.partnerId) {
      _unlisten(oldWidget.appState);
      _revision++;
      _myTurn = null;
      _online = widget.appState.socketConnected;
      _listen();
    }
  }

  void _listen() {
    final app = widget.appState;
    app.addListener(_onAppChanged);
    _subscriptions.addAll([
      app.onGameState.listen(_onGameChanged),
      app.onGameClosed.listen((_) => _onGameChanged(null)),
      app.onGameInvite.listen((_) => _onGameChanged(null)),
    ]);
    if (_online) unawaited(_sync());
  }

  void _unlisten(AppState app) {
    app.removeListener(_onAppChanged);
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  bool get _currentScope {
    final app = widget.appState;
    return app.user?.id == widget.playerId &&
        app.pair?.id == widget.pairId &&
        app.pair?.partner.id == widget.partnerId;
  }

  void _onAppChanged() {
    if (!mounted) return;
    final online = _currentScope && widget.appState.socketConnected;
    if (_online == online) return;
    _online = online;
    _revision++;
    _publish(null);
    if (online) unawaited(_sync());
  }

  void _onGameChanged(Map<dynamic, dynamic>? snapshot) {
    if (!mounted || !_online || !_currentScope) return;
    _revision++;
    _publish(_eligibleTurn(snapshot));
  }

  Future<void> _sync() async {
    if (!_currentScope) return;
    final revision = ++_revision;
    Map<dynamic, dynamic>? snapshot;
    try {
      snapshot = await widget.loadSnapshot(widget.appState);
    } catch (_) {
      // Ordinary Games still offers error/retry; never show a stale resume CTA.
    }
    if (!mounted || !_online || !_currentScope || revision != _revision) return;
    _publish(_eligibleTurn(snapshot));
  }

  bool? _eligibleTurn(Map<dynamic, dynamic>? snapshot) {
    if (snapshot == null ||
        snapshot['type'] != 'chess' ||
        snapshot['status'] != 'playing') {
      return null;
    }
    final players = snapshot['players'];
    final state = snapshot['state'];
    if (players is! List ||
        players.length != 2 ||
        !players.contains(widget.playerId) ||
        !players.contains(widget.partnerId) ||
        state is! Map ||
        state['winner'] != null ||
        state['draw'] == true) {
      return null;
    }
    final turn = state['turn'];
    if (turn != 'w' && turn != 'b') return null;
    return players[turn == 'w' ? 0 : 1] == widget.playerId;
  }

  void _publish(bool? myTurn) {
    if (_myTurn != myTurn) setState(() => _myTurn = myTurn);
  }

  @override
  void dispose() {
    _unlisten(widget.appState);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final turn = _myTurn;
    if (turn == null || !_currentScope || !_online) {
      return const SizedBox.shrink();
    }
    final colors = PairzeeColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PairFocalGlass(
        scene: PairGlassScene.arcade,
        radius: 20,
        padding: EdgeInsets.zero,
        child: ListTile(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: colors.activePillGrad,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(Icons.play_arrow_rounded, color: colors.activePillInk),
          ),
          title: const Text('Resume Chess',
              style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(turn ? 'Your turn' : 'Waiting for your pair'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () {
            if (_online && _currentScope && _myTurn != null) widget.onResume();
          },
        ),
      ),
    );
  }
}
