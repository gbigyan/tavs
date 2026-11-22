import 'dart:math';

import '../game.dart';
import 'most_likely_to_prompts.dart';

/// Most Likely To: a prompt ("Who's most likely to miss their own flight?")
/// and everyone votes, anonymously, for one player. The most-voted player
/// wins the title; everyone who voted for a title winner read the room
/// and scores.
///
/// Phases: `lobby` → (`vote` → `reveal`) × prompts → `done`.
///
/// Votes stay secret, even at the reveal: players see how many votes each
/// person got, never who cast them.
///
/// Actions:
/// - `{type: start, rounds?}` from `lobby` or `done`. Anyone.
/// - `{type: vote, target}` during `vote`; changeable until all have voted.
///   Voting for yourself is allowed.
/// - `{type: timeout, round}` from the host when voting time is up.
/// - `{type: next, round}` from `reveal`. Anyone, or the host after a pause.
class MostLikelyToGame extends GameRules {
  const MostLikelyToGame({
    this.prompts = mostLikelyToPrompts,
    this.voteTime = const Duration(seconds: 25),
    this.revealTime = const Duration(seconds: 10),
  });

  final List<String> prompts;
  final Duration voteTime;
  final Duration revealTime;

  static const roundOptions = [5, 10, 15];
  static const defaultRounds = 10;

  /// For voting with the room: picking a title winner.
  static const matchPoints = 1;

  @override
  String get id => 'most_likely_to';

  @override
  String get displayName => 'Most Likely To';

  @override
  int get minPlayers => 3;

  @override
  int get maxPlayers => 8;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'phase': 'lobby',
        'players': List<String>.of(playerIds),
        'rounds': defaultRounds,
        'round': 0,
        'scores': <String, Object?>{for (final p in playerIds) p: 0},
        'history': <Object?>[],
        'voteSeconds': voteTime.inSeconds,
      };

  @override
  Map<String, Object?> apply(
    Map<String, Object?> state,
    String playerId,
    Map<String, Object?> action,
    Random random,
  ) {
    final phase = state['phase'];
    final round = state['round'];

    switch (action['type']) {
      case 'start':
        if (phase != 'lobby' && phase != 'done') return state;
        final players = _players(state);
        if (players.length < minPlayers) {
          throw IllegalAction(
              'Most Likely To needs at least $minPlayers players');
        }
        final requested = action['rounds'];
        final rounds = requested is int && requested >= 1 && requested <= 50
            ? requested
            : state['rounds'] as int? ?? defaultRounds;
        final deck = List<int>.generate(prompts.length, (i) => i)
          ..shuffle(random);
        return _startRound({
          ...state,
          'rounds': min(rounds, prompts.length),
          'round': -1,
          'deck': deck.take(min(rounds, prompts.length)).toList(),
          'scores': <String, Object?>{for (final p in players) p: 0},
          'history': <Object?>[],
        });

      case 'vote':
        if (phase != 'vote') return state;
        final inRound = _roundPlayers(state);
        final target = action['target'];
        if (!inRound.contains(playerId)) {
          throw const IllegalAction('You join in from the next prompt');
        }
        if (target is! String || !_players(state).contains(target)) {
          throw const IllegalAction('Pick someone');
        }
        final votes = {..._map(state['votes']), playerId: target};
        final next = {...state, 'votes': votes};
        return votes.length >= inRound.length ? _reveal(next) : next;

      case 'timeout':
        if (playerId != hostPlayerId ||
            phase != 'vote' ||
            action['round'] != round) {
          return state;
        }
        return _reveal(state);

      case 'next':
        if (phase != 'reveal' || action['round'] != round) return state;
        return _startRound(state);

      default:
        throw IllegalAction('Unknown action: ${action['type']}');
    }
  }

  @override
  GameTimer? timer(Map<String, Object?> state) {
    final round = state['round'];
    return switch (state['phase']) {
      'vote' => GameTimer(
          key: 'vote:$round',
          after: voteTime,
          action: {'type': 'timeout', 'round': round},
        ),
      'reveal' => GameTimer(
          key: 'reveal:$round',
          after: revealTime,
          action: {'type': 'next', 'round': round},
        ),
      _ => null,
    };
  }

  @override
  Map<String, Object?> playerJoined(
    Map<String, Object?> state,
    String playerId,
  ) {
    final players = _players(state);
    if (players.contains(playerId)) return state;
    // Newcomers can be voted for right away and vote from the next prompt.
    return {
      ...state,
      'players': [...players, playerId],
      'scores': {..._map(state['scores']), playerId: 0},
    };
  }

  @override
  Map<String, Object?> playerLeft(Map<String, Object?> state, String playerId) {
    final players = [
      for (final p in _players(state))
        if (p != playerId) p,
    ];
    final roundPlayers = [
      for (final p in _roundPlayers(state))
        if (p != playerId) p,
    ];
    final next = <String, Object?>{
      ...state,
      'players': players,
      'roundPlayers': roundPlayers,
      'votes': {
        for (final e in _map(state['votes']).entries)
          if (e.key != playerId && e.value != playerId) e.key: e.value,
      },
    };
    if (players.length < minPlayers) return {...next, 'phase': 'lobby'};
    if (state['phase'] == 'vote' &&
        _map(next['votes']).length >= roundPlayers.length) {
      return _reveal(next);
    }
    return next;
  }

  @override
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) {
    final votes = _map(state['votes']);
    final view = <String, Object?>{...state}
      ..remove('deck')
      ..remove('votes');
    // Who has voted is public; who they voted for never is.
    view['voted'] = votes.keys.toList();
    if (votes.containsKey(playerId)) view['myVote'] = votes[playerId];
    return view;
  }

  // -------------------------------------------------------------------------

  Map<String, Object?> _startRound(Map<String, Object?> state) {
    final round = (state['round'] as int) + 1;
    final deck = _list(state['deck']).cast<int>();
    if (round >= deck.length) {
      return {...state, 'phase': 'done', 'round': round};
    }
    return {
      ...state,
      'phase': 'vote',
      'round': round,
      'prompt': prompts[deck[round]],
      'roundPlayers': List<String>.of(_players(state)),
      'votes': <String, Object?>{},
      'tally': <String, Object?>{},
      'winners': <Object?>[],
      'gains': <String, Object?>{},
    };
  }

  Map<String, Object?> _reveal(Map<String, Object?> state) {
    final votes = _map(state['votes']);
    final tally = <String, int>{};
    for (final target in votes.values) {
      tally[target as String] = (tally[target] ?? 0) + 1;
    }
    final top = tally.values.fold<int>(0, max);
    final winners = [
      for (final p in _players(state))
        if (top > 0 && tally[p] == top) p,
    ];
    final gains = <String, int>{
      for (final e in votes.entries)
        if (winners.contains(e.value)) e.key: matchPoints,
    };
    final scores = _map(state['scores']);
    gains.forEach((p, g) {
      if (scores.containsKey(p)) scores[p] = (scores[p] as int? ?? 0) + g;
    });
    return {
      ...state,
      'phase': 'reveal',
      'tally': tally,
      'winners': winners,
      'gains': gains,
      'scores': scores,
      'history': [
        ..._list(state['history']),
        {'prompt': state['prompt'], 'winners': winners, 'tally': tally},
      ],
    };
  }

  static List<String> _players(Map<String, Object?> state) =>
      (state['players'] as List).cast<String>();

  static List<String> _roundPlayers(Map<String, Object?> state) =>
      ((state['roundPlayers'] as List?) ?? const []).cast<String>();

  static List<Object?> _list(Object? value) =>
      value is List ? List<Object?>.of(value) : <Object?>[];

  static Map<String, Object?> _map(Object? value) =>
      value is Map ? Map<String, Object?>.from(value) : <String, Object?>{};
}
