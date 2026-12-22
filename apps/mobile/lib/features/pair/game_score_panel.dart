import 'package:flutter/material.dart';

import '../../theme/pairzee_theme.dart';

/// All values come from the same server snapshot as the board.
class GameScorePanel extends StatelessWidget {
  const GameScorePanel({
    super.key,
    required this.type,
    required this.state,
    required this.me,
    required this.partnerName,
    required this.round,
    this.series,
  });

  final String type;
  final Map<String, dynamic> state;
  final int me;
  final String partnerName;
  final int round;
  final Map? series;

  int? _at(Object? values, int index) =>
      values is List && values.length > index && values[index] is int
          ? values[index] as int
          : null;

  int? _checkers(int player) {
    final board = state['board'];
    return board is List
        ? board.whereType<Map>().where((piece) => piece['p'] == player).length
        : null;
  }

  int? _shipsSunk(int player) {
    final boards = state['boards'];
    if (boards is! List || boards.length != 2) return null;
    final enemy = boards[1 - player];
    final ships = enemy is Map ? enemy['ships'] : null;
    return ships is List
        ? ships.whereType<Map>().where((ship) => ship['sunk'] == true).length
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final hasSeries = _at(series?['wins'], 0) != null &&
        _at(series?['wins'], 1) != null &&
        series?['draws'] is int;
    final draws = hasSeries ? series!['draws'] as int : 0;
    final (title, hint, roles, int? Function(int) valueFor) = switch (type) {
      'pong' => (
          'Points',
          'First to 7 wins',
          ['Left paddle', 'Right paddle'],
          (int p) => _at(state['score'], p),
        ),
      'reversi' => (
          'Discs on board',
          'Most discs at the end wins',
          ['Teal', 'Pink'],
          (int p) => _at(state['counts'], p),
        ),
      'checkers' => (
          'Pieces left',
          'Includes kings',
          ['Teal', 'Pink'],
          _checkers,
        ),
      'dots' => (
          'Boxes claimed',
          'Most boxes wins',
          ['Teal · Diamond', 'Pink · Circle'],
          (int p) => _at(state['scores'], p),
        ),
      'mancala' => (
          'Stones in store',
          'Most stored stones wins',
          ['Your store', 'Partner store'],
          (int p) => _at(state['pits'], p == 0 ? 6 : 13),
        ),
      'battleship' => (
          'Enemy ships sunk',
          'Sink all 4 to win',
          ['', ''],
          _shipsSunk,
        ),
      _ => (
          hasSeries ? 'Round wins' : 'Round result',
          hasSeries
              ? 'Round $round · $draws ${draws == 1 ? 'draw' : 'draws'}'
              : 'Round $round',
          switch (type) {
            'tictactoe' => ['X', 'O'],
            'connect4' => ['Teal', 'Pink'],
            'chess' => ['White', 'Black'],
            _ => ['', ''],
          },
          (int p) => _at(series?['wins'], p),
        ),
    };
    final style = Theme.of(context).textTheme;
    final hasBoardColors = const {
      'tictactoe',
      'connect4',
      'pong',
      'reversi',
      'checkers',
      'dots',
    }.contains(type);

    Widget side(int player) {
      final own = player == me;
      final value = valueFor(player);
      final label = own ? 'You' : partnerName;
      final role = type == 'mancala'
          ? (own ? 'Your store' : 'Partner store')
          : roles[player];
      final result = state['draw'] == true
          ? 'Draw'
          : state['winner'] == null
              ? 'In play'
              : state['winner'] == player
                  ? 'Won'
                  : 'Lost';
      final score = value == null
          ? (title == 'Round result' ? result : 'Not available')
          : '$value';
      final isStatus = value == null;
      return Semantics(
        key: ValueKey(own ? 'score-you' : 'score-partner'),
        label: '$label${role.isEmpty ? '' : ', $role'}, $score',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (hasBoardColors) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: player == 0 ? c.tide : c.ember,
                      ),
                      child: const SizedBox.square(dimension: 8),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.labelLarge?.copyWith(
                        color: c.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                isStatus && score == 'Not available' ? '—' : score,
                key: ValueKey(own ? 'score-you-value' : 'score-partner-value'),
                textAlign: TextAlign.center,
                style: (isStatus ? style.titleSmall : style.headlineSmall)
                    ?.copyWith(
                  color: c.ink,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (role.isNotEmpty)
                Text(
                  role,
                  textAlign: TextAlign.center,
                  style: style.labelSmall?.copyWith(color: c.ink2),
                ),
            ],
          ),
        ),
      );
    }

    return Container(
      key: const ValueKey('game-score-panel'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
      decoration: BoxDecoration(
        color: c.isDark ? c.glass : c.glassSolid,
        border: Border.all(color: c.edge),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: style.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: style.labelSmall?.copyWith(color: c.ink2),
          ),
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: side(me)),
              Container(
                width: 1,
                height: 42,
                margin: const EdgeInsets.only(top: 9),
                color: c.edgeStrong,
              ),
              Expanded(child: side(1 - me)),
            ],
          ),
        ],
      ),
    );
  }
}
