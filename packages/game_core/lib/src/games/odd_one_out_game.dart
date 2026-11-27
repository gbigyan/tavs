import 'dart:math';

import '../game.dart';
import 'odd_one_out_words.dart';
import 'sketch_game.dart' show SketchGame;

/// Odd One Out: everyone gets the same secret word except one hidden player,
/// the odd one out, who only learns the category. Players take turns giving
/// a short clue, then vote on who is bluffing. A caught odd one out gets a
/// last chance to steal the round by guessing the word.
///
/// Phases per round: `clues` → `vote` → (`guess`) → `reveal`.
/// Around them: `lobby` → rounds → `done`.
///
/// Scoring:
/// - +[catchPoints] for every vote on the odd one out.
/// - +[escapePoints] to the odd one out if they are not caught.
/// - +[stealPoints] to a caught odd one out who guesses the word.
///
/// Actions:
/// - `{type: start, rounds?, categories?}` from `lobby` or `done`. Anyone.
///   [categories] names the categories to draw words from; leave it out
///   (or send none that exist) to play them all.
/// - `{type: clue, text}` from whoever's turn it is to give a clue.
/// - `{type: vote, target}` during `vote`; can be changed until all vote.
/// - `{type: guessWord, text}` from the caught odd one out during `guess`.
/// - `{type: timeout, phase, round, index?}` from the host when time is up.
/// - `{type: next, round}` from `reveal`. Anyone, or the host after a pause.
class OddOneOutGame extends GameRules {
  const OddOneOutGame({
    this.categories = oddOneOutCategories,
    this.clueTime = const Duration(seconds: 30),
    this.voteTime = const Duration(seconds: 45),
    this.guessTime = const Duration(seconds: 25),
    this.revealTime = const Duration(seconds: 12),
  });

  final List<({String name, List<String> words})> categories;
  final Duration clueTime;
  final Duration voteTime;
  final Duration guessTime;
  final Duration revealTime;

  static const roundOptions = [3, 5, 7];
  static const defaultRounds = 5;
  static const catchPoints = 2;
  static const escapePoints = 3;
  static const stealPoints = 2;
  static const maxClueLength = 30;

  @override
  String get id => 'odd_one_out';

  @override
  String get displayName => 'Odd One Out';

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
        'clueSeconds': clueTime.inSeconds,
        'voteSeconds': voteTime.inSeconds,
        'guessSeconds': guessTime.inSeconds,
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
          throw IllegalAction('Odd One Out needs at least $minPlayers players');
        }
        final requested = action['rounds'];
        final rounds = requested is int && requested >= 1 && requested <= 20
            ? requested
            : state['rounds'] as int? ?? defaultRounds;
        return _startRound({
          ...state,
          'rounds': rounds,
          'chosen': _chosen(action['categories']),
          'round': -1,
          'scores': <String, Object?>{for (final p in players) p: 0},
          'history': <Object?>[],
          'seen': <Object?>[],
        }, random);

      case 'next':
        if (phase != 'reveal' || action['round'] != round) return state;
        return _startRound(state, random);

      case 'timeout':
        if (playerId != hostPlayerId ||
            action['phase'] != phase ||
            action['round'] != round) {
          return state;
        }
        return switch (phase) {
          'clues' when action['index'] == state['clueIndex'] =>
            _addClue(state, '…'),
          'vote' => _resolveVotes(state),
          'guess' => _endRound(state, stolen: false),
          _ => state,
        };

      case 'clue':
        if (phase != 'clues') return state;
        if (playerId != _currentClueGiver(state)) {
          throw const IllegalAction('Wait for your turn to give a clue');
        }
        var text = (action['text'] as String? ?? '').trim();
        if (text.isEmpty) throw const IllegalAction('Type a clue');
        if (text.length > maxClueLength) {
          text = text.substring(0, maxClueLength);
        }
        return _addClue(state, text);

      case 'vote':
        if (phase != 'vote') return state;
        final inRound = _roundPlayers(state);
        final target = action['target'];
        if (!inRound.contains(playerId)) {
          throw const IllegalAction('You join in next round');
        }
        if (target is! String || !inRound.contains(target)) {
          throw const IllegalAction('Pick someone to vote for');
        }
        if (target == playerId) {
          throw const IllegalAction('You cannot vote for yourself');
        }
        final votes = {..._map(state['votes']), playerId: target};
        final next = {...state, 'votes': votes};
        return votes.length >= inRound.length ? _resolveVotes(next) : next;

      case 'guessWord':
        if (phase != 'guess' || playerId != state['outsider']) return state;
        final text = (action['text'] as String? ?? '').trim();
        if (text.isEmpty) return state;
        return _endRound(
          {...state, 'outsiderGuess': text},
          stolen: SketchGame.matchesWord(text, state['word'] as String? ?? ''),
        );

      default:
        throw IllegalAction('Unknown action: ${action['type']}');
    }
  }

  @override
  GameTimer? timer(Map<String, Object?> state) {
    final round = state['round'];
    return switch (state['phase']) {
      'clues' => GameTimer(
          key: 'clue:$round:${state['clueIndex']}',
          after: clueTime,
          action: {
            'type': 'timeout',
            'phase': 'clues',
            'round': round,
            'index': state['clueIndex'],
          },
        ),
      'vote' => GameTimer(
          key: 'vote:$round',
          after: voteTime,
          action: {'type': 'timeout', 'phase': 'vote', 'round': round},
        ),
      'guess' => GameTimer(
          key: 'guess:$round',
          after: guessTime,
          action: {'type': 'timeout', 'phase': 'guess', 'round': round},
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
    // Newcomers sit out the round in progress and play from the next one.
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
    var next = <String, Object?>{
      ...state,
      'players': players,
      'roundPlayers': roundPlayers,
      'votes': {
        for (final e in _map(state['votes']).entries)
          if (e.key != playerId && e.value != playerId) e.key: e.value,
      },
    };
    final phase = state['phase'];
    final active = phase == 'clues' || phase == 'vote' || phase == 'guess';
    if (players.length < minPlayers) {
      return {...next, 'phase': 'lobby'};
    }
    if (!active) return next;
    // Without the odd one out the round cannot go on.
    if (state['outsider'] == playerId) {
      return _endRound(next, stolen: false, result: 'void');
    }
    if (phase == 'clues') {
      final order = [
        for (final p in _list(state['clueOrder']))
          if (p != playerId) p,
      ];
      final given = _list(state['clues']).length;
      next = {...next, 'clueOrder': order};
      if (given >= order.length) return _startVote(next);
      return {...next, 'clueIndex': given};
    }
    if (phase == 'vote' && _map(next['votes']).length >= roundPlayers.length) {
      return _resolveVotes(next);
    }
    return next;
  }

  @override
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) {
    final view = <String, Object?>{...state}..remove('seen');
    final phase = state['phase'];
    final secret = phase == 'clues' || phase == 'vote' || phase == 'guess';
    if (secret) {
      final isOutsider = state['outsider'] == playerId;
      view['youAreOutsider'] = isOutsider;
      view.remove('outsider');
      if (isOutsider) view.remove('word');
      // Everyone sees who has voted, but only their own vote.
      final votes = _map(state['votes']);
      view['voted'] = votes.keys.toList();
      view['votes'] = {
        if (votes.containsKey(playerId)) playerId: votes[playerId],
      };
    }
    // Once caught, everyone knows who it was.
    if (phase == 'guess') view['caught'] = state['outsider'];
    return view;
  }

  // -------------------------------------------------------------------------

  Map<String, Object?> _startRound(Map<String, Object?> state, Random random) {
    final round = (state['round'] as int) + 1;
    if (round >= (state['rounds'] as int)) {
      return {...state, 'phase': 'done', 'round': round};
    }
    final players = _players(state);
    // A word from the chosen categories this game has not had yet; once
    // they are all used, any word from them.
    final chosen = _list(state['chosen']).cast<String>().toSet();
    final allowed = [
      for (var c = 0; c < categories.length; c++)
        if (chosen.isEmpty || chosen.contains(categories[c].name)) c,
    ];
    final seen = _list(state['seen']).cast<String>().toSet();
    List<(int, int)> poolOf(bool fresh) => [
          for (final c in allowed)
            for (var w = 0; w < categories[c].words.length; w++)
              if (!fresh || !seen.contains('$c:$w')) (c, w),
        ];
    var pool = poolOf(true);
    if (pool.isEmpty) pool = poolOf(false);
    final (c, w) = pool[random.nextInt(pool.length)];
    final category = categories[c];
    final order = [...players]..shuffle(random);
    return {
      ...state,
      'phase': 'clues',
      'round': round,
      'roundPlayers': List<String>.of(players),
      'category': category.name,
      'word': category.words[w],
      'outsider': players[random.nextInt(players.length)],
      'clueOrder': order,
      'clueIndex': 0,
      'clues': <Object?>[],
      'votes': <String, Object?>{},
      'outsiderGuess': null,
      'result': null,
      'gains': <String, Object?>{},
      'seen': [...seen, '$c:$w'],
    };
  }

  String? _currentClueGiver(Map<String, Object?> state) {
    final order = _list(state['clueOrder']);
    final i = state['clueIndex'] as int? ?? 0;
    return i < order.length ? order[i] as String : null;
  }

  Map<String, Object?> _addClue(Map<String, Object?> state, String text) {
    final by = _currentClueGiver(state);
    if (by == null) return state;
    final clues = [
      ..._list(state['clues']),
      {'by': by, 'text': text},
    ];
    final next = {
      ...state,
      'clues': clues,
      'clueIndex': (state['clueIndex'] as int) + 1,
    };
    return clues.length >= _list(state['clueOrder']).length
        ? _startVote(next)
        : next;
  }

  Map<String, Object?> _startVote(Map<String, Object?> state) =>
      {...state, 'phase': 'vote', 'votes': <String, Object?>{}};

  /// Counts the votes. The odd one out is caught only if they alone got the
  /// most votes.
  Map<String, Object?> _resolveVotes(Map<String, Object?> state) {
    final counts = <String, int>{};
    for (final target in _map(state['votes']).values) {
      counts[target as String] = (counts[target] ?? 0) + 1;
    }
    final top = counts.values.fold<int>(0, max);
    final leaders = [
      for (final e in counts.entries)
        if (e.value == top) e.key,
    ];
    final caught =
        top > 0 && leaders.length == 1 && leaders.single == state['outsider'];
    if (caught) return {...state, 'phase': 'guess'};
    return _endRound(state, stolen: false, result: 'escaped');
  }

  Map<String, Object?> _endRound(
    Map<String, Object?> state, {
    required bool stolen,
    String? result,
  }) {
    final outsider = state['outsider'] as String?;
    final outcome = result ?? (stolen ? 'stolen' : 'caught');
    final gains = <String, int>{};
    if (outcome != 'void') {
      _map(state['votes']).forEach((voter, target) {
        if (target == outsider) {
          gains[voter] = (gains[voter] ?? 0) + catchPoints;
        }
      });
      if (outsider != null && outcome == 'escaped') {
        gains[outsider] = (gains[outsider] ?? 0) + escapePoints;
      }
      if (outsider != null && outcome == 'stolen') {
        gains[outsider] = (gains[outsider] ?? 0) + stealPoints;
      }
    }
    final scores = _map(state['scores']);
    gains.forEach((p, g) {
      if (scores.containsKey(p)) scores[p] = (scores[p] as int? ?? 0) + g;
    });
    return {
      ...state,
      'phase': 'reveal',
      'result': outcome,
      'scores': scores,
      'gains': gains,
      'history': [
        ..._list(state['history']),
        {
          'category': state['category'],
          'word': state['word'],
          'outsider': outsider,
          'result': outcome,
          'votes': state['votes'],
        },
      ],
    };
  }

  /// The category names asked for that exist, in the list's order. Empty
  /// means all of them.
  List<String> _chosen(Object? raw) {
    if (raw is! List) return const [];
    final wanted = raw.whereType<String>().toSet();
    return [
      for (final c in categories)
        if (wanted.contains(c.name)) c.name,
    ];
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
