import 'dart:math';

import '../game.dart';
import 'odd_one_out_words.dart';

/// Hangman, played with a balloon: one player sets a secret word and
/// everyone else guesses letters at the same time, each on their own copy.
/// Every wrong letter lets some air out of a guesser's balloon; the
/// [maxMisses]th pops it and they are out for the round.
///
/// Phases per round: `choose` → `guess` → `reveal`.
/// Around them: `lobby` → rounds → `done`.
///
/// The setter's role goes round the players in join order until everyone
/// has set `turnsEach` words. Someone who joins mid-game watches the round
/// in progress and joins the rotation. Fewer than two players sends the
/// room back to the lobby.
///
/// Scoring:
/// - A guesser who solves it: [solveBase] plus one point for every miss
///   they had left, and [firstBonus] more for the first to solve.
/// - The setter: one point for every miss the guessers made, but only if at
///   least one of them solved it (at most [maxSetterPoints]). A fair but
///   tricky word pays; an impossible one does not.
///
/// Actions:
/// - `{type: start, turnsEach?}` from `lobby` or `done`. Anyone.
/// - `{type: shuffle}` the setter, while choosing: another suggestion.
/// - `{type: set, word?, category?}` the setter, while choosing: their own
///   word with an optional hint, or the suggestion when [word] is absent.
/// - `{type: letter, letter}` a guesser: one letter, A to Z.
/// - `{type: solve, text}` a guesser: the whole answer. A wrong one costs
///   [wrongSolveCost] misses.
/// - `{type: timeout, phase, round}` from the host when time is up, or
///   [finishTime] after every guesser is done (`finished` is then true).
/// - `{type: next, round}` from `reveal`. Anyone, or the host after a pause.
class HangmanGame extends GameRules {
  const HangmanGame({
    this.categories = oddOneOutCategories,
    this.chooseTime = const Duration(seconds: 45),
    this.guessTime = const Duration(seconds: 120),
    this.revealTime = const Duration(seconds: 12),
    this.finishTime = const Duration(seconds: 2),
  });

  final List<({String name, List<String> words})> categories;
  final Duration chooseTime;
  final Duration guessTime;
  final Duration revealTime;

  /// A pause once every guesser has solved it or popped, so the last pop
  /// or solve can play out before the answer is shown.
  final Duration finishTime;

  static const turnsEachOptions = [1, 2, 3];
  static const defaultTurnsEach = 2;
  static const maxMisses = 6;
  static const wrongSolveCost = 2;
  static const solveBase = 4;
  static const firstBonus = 2;
  static const maxSetterPoints = 10;
  static const minLetters = 3;
  static const maxWordLength = 30;
  static const maxCategoryLength = 24;

  @override
  String get id => 'hangman';

  @override
  String get displayName => 'Hangman';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 8;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'phase': 'lobby',
        'players': List<String>.of(playerIds),
        'turnsEach': defaultTurnsEach,
        'round': 0,
        'scores': <String, Object?>{for (final p in playerIds) p: 0},
        'setCounts': <String, Object?>{},
        'history': <Object?>[],
        'chooseSeconds': chooseTime.inSeconds,
        'guessSeconds': guessTime.inSeconds,
        'maxMisses': maxMisses,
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
          throw const IllegalAction('Waiting for at least one more player');
        }
        final requested = action['turnsEach'];
        final turnsEach = requested is int && requested >= 1 && requested <= 5
            ? requested
            : state['turnsEach'] as int? ?? defaultTurnsEach;
        return _startRound({
          ...state,
          'turnsEach': turnsEach,
          'round': -1,
          'scores': <String, Object?>{for (final p in players) p: 0},
          'setCounts': <String, Object?>{},
          'history': <Object?>[],
          'setter': null,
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
          'choose' => _startGuessing(state, _map(state['suggestion'])),
          'guess' => _endRound(state,
              result: state['finished'] == true ? 'done' : 'time'),
          _ => state,
        };
    }

    if (!_players(state).contains(playerId)) return state;

    switch (action['type']) {
      case 'shuffle':
      case 'set':
        if (phase != 'choose') return state;
        if (playerId != state['setter']) {
          throw const IllegalAction('Someone else is picking the word');
        }
        if (action['type'] == 'shuffle') return _withSuggestion(state, random);
        final raw = action['word'];
        if (raw == null) {
          return _startGuessing(state, _map(state['suggestion']));
        }
        final word = cleanWord(raw is String ? raw : '');
        final hint = cleanCategory(action['category']);
        return _startGuessing(state, {'word': word, 'category': hint},
            custom: true);

      case 'letter':
      case 'solve':
        if (phase != 'guess') return state;
        if (playerId == state['setter']) {
          throw const IllegalAction('You set this word');
        }
        final progress = _map(state['progress']);
        if (!progress.containsKey(playerId)) {
          throw const IllegalAction('You join in next round');
        }
        final mine = _map(progress[playerId]);
        if (mine['solved'] == true || mine['out'] == true) return state;
        if (state['finished'] == true) return state;
        final word = state['word'] as String;
        if (action['type'] == 'letter') {
          final letter = _letter(action['letter']);
          final letters = _list(mine['letters']).cast<String>();
          if (letters.contains(letter)) return state;
          mine['letters'] = [...letters, letter];
          if (!word.contains(letter)) {
            mine['misses'] = (mine['misses'] as int? ?? 0) + 1;
          }
        } else {
          final text = (action['text'] as String? ?? '').trim();
          if (text.isEmpty) return state;
          if (_lettersOnly(text) == _lettersOnly(word)) {
            mine['solvedByWord'] = true;
          } else {
            mine['misses'] =
                min(maxMisses, (mine['misses'] as int? ?? 0) + wrongSolveCost);
            mine['wrongWords'] = [
              ..._list(mine['wrongWords']),
              text.length > maxWordLength
                  ? text.substring(0, maxWordLength)
                  : text,
            ];
          }
        }
        return _afterGuess(state, playerId, mine);

      default:
        throw IllegalAction('Unknown action: ${action['type']}');
    }
  }

  @override
  GameTimer? timer(Map<String, Object?> state) {
    final round = state['round'];
    return switch (state['phase']) {
      'choose' => GameTimer(
          key: 'choose:$round',
          after: chooseTime,
          action: {'type': 'timeout', 'phase': 'choose', 'round': round},
        ),
      'guess' => state['finished'] == true
          ? GameTimer(
              key: 'finish:$round',
              after: finishTime,
              action: {'type': 'timeout', 'phase': 'guess', 'round': round},
            )
          : GameTimer(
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
    // Newcomers watch the round in progress, then join the rotation.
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
    final progress = _map(state['progress'])..remove(playerId);
    final next = <String, Object?>{
      ...state,
      'players': players,
      'progress': progress,
    };
    final phase = state['phase'];
    if (players.length < minPlayers) {
      return {...next, 'phase': 'lobby', 'setter': null};
    }
    if (phase != 'choose' && phase != 'guess') return next;
    // Nobody can finish a round without its word's setter.
    if (state['setter'] == playerId) return _endRound(next, result: 'void');
    if (phase == 'guess' && _allDone(progress)) {
      return {...next, 'finished': true};
    }
    return next;
  }

  /// While a round is on, guessers see only their own letters and the
  /// word with the letters they have not found blanked out; of the others
  /// they see how many misses each has and whether they are finished.
  @override
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) {
    final view = <String, Object?>{...state}..remove('seen');
    final phase = state['phase'];
    final setter = state['setter'];
    if (phase == 'choose' && playerId != setter) view.remove('suggestion');
    if (phase == 'guess' && playerId != setter) {
      final word = state['word'] as String? ?? '';
      final progress = _map(state['progress']);
      final mine = _map(progress[playerId]);
      view.remove('word');
      final done = mine['solved'] == true || mine['out'] == true;
      view['masked'] = done
          ? word
          : mask(word, _list(mine['letters']).cast<String>().toSet());
      view['progress'] = {
        for (final e in progress.entries)
          e.key: e.key == playerId
              ? e.value
              : {
                  for (final f in _map(e.value).entries)
                    if (f.key != 'letters' && f.key != 'wrongWords')
                      f.key: f.value,
                },
      };
    }
    return view;
  }

  // -------------------------------------------------------------------------

  /// [word] with every letter not in [found] replaced by `_`. Spaces,
  /// hyphens and apostrophes always show.
  static String mask(String word, Set<String> found) => String.fromCharCodes([
        for (final c in word.codeUnits)
          _isLetter(c) && !found.contains(String.fromCharCode(c)) ? 0x5F : c,
      ]);

  /// The distinct letters in [word].
  static Set<String> lettersIn(String word) => {
        for (final c in word.codeUnits)
          if (_isLetter(c)) String.fromCharCode(c),
      };

  /// A setter's own word, tidied up: capitals, single spaces. Throws when
  /// it cannot be played.
  static String cleanWord(String raw) {
    final word = raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    if (word.isEmpty) throw const IllegalAction('Type a word');
    if (!RegExp(r"^[A-Z][A-Z '\-]*[A-Z]$").hasMatch(word)) {
      throw const IllegalAction(
          'Use letters only (spaces, hyphens and apostrophes are fine)');
    }
    if (word.length > maxWordLength) {
      throw const IllegalAction('Keep it under $maxWordLength characters');
    }
    if (word.replaceAll(RegExp(r'[^A-Z]'), '').length < minLetters) {
      throw const IllegalAction('Pick a word with a few more letters');
    }
    return word;
  }

  /// An optional hint from the setter, or null.
  static String? cleanCategory(Object? raw) {
    if (raw is! String) return null;
    final text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return null;
    return text.length > maxCategoryLength
        ? text.substring(0, maxCategoryLength)
        : text;
  }

  /// Points for a guesser who solved it with [misses] and was or was not
  /// the [first] to.
  static int solvePoints(int misses, {required bool first}) =>
      solveBase + max(0, maxMisses - misses).toInt() + (first ? firstBonus : 0);

  /// The setter whose turn is next, after the last one, who still has
  /// words to set; null when everyone has set their share.
  static String? nextSetter(Map<String, Object?> state) {
    final players = _players(state);
    if (players.isEmpty) return null;
    final counts = _map(state['setCounts']);
    final turnsEach = state['turnsEach'] as int? ?? defaultTurnsEach;
    final last = players.indexOf(state['setter'] as String? ?? '');
    for (var step = 1; step <= players.length; step++) {
      final p = players[(last + step) % players.length];
      if ((counts[p] as int? ?? 0) < turnsEach) return p;
    }
    return null;
  }

  /// Rounds played so far (including the current one) and the total, for
  /// "Round 3 of 8". Both count only the players still here.
  static (int, int) roundProgress(Map<String, Object?> state) {
    final players = _players(state);
    final counts = _map(state['setCounts']);
    final turnsEach = state['turnsEach'] as int? ?? defaultTurnsEach;
    final played =
        players.fold<int>(0, (sum, p) => sum + (counts[p] as int? ?? 0));
    return (played, players.length * turnsEach);
  }

  Map<String, Object?> _startRound(Map<String, Object?> state, Random random) {
    final setter = nextSetter(state);
    final round = (state['round'] as int? ?? -1) + 1;
    if (setter == null) {
      return {...state, 'phase': 'done', 'round': round, 'setter': null};
    }
    final counts = _map(state['setCounts']);
    return _withSuggestion({
      ...state,
      'phase': 'choose',
      'round': round,
      'setter': setter,
      'setCounts': {...counts, setter: (counts[setter] as int? ?? 0) + 1},
      'word': null,
      'category': null,
      'custom': false,
      'progress': <String, Object?>{},
      'solvers': <Object?>[],
      'gains': <String, Object?>{},
      'result': null,
    }, random);
  }

  /// A word from the list this game has not had yet, for the setter to use
  /// or swap.
  Map<String, Object?> _withSuggestion(
      Map<String, Object?> state, Random random) {
    var seen = _list(state['seen']).cast<String>().toSet();
    List<(int, int)> poolOf(Set<String> seen) => [
          for (var c = 0; c < categories.length; c++)
            for (var w = 0; w < categories[c].words.length; w++)
              if (!seen.contains('$c:$w') && _playable(categories[c].words[w]))
                (c, w),
        ];
    var pool = poolOf(seen);
    if (pool.isEmpty) {
      seen = {};
      pool = poolOf(seen);
    }
    final (c, w) = pool[random.nextInt(pool.length)];
    return {
      ...state,
      'suggestion': {
        'word': cleanWord(categories[c].words[w]),
        'category': categories[c].name,
      },
      'seen': [...seen, '$c:$w'],
    };
  }

  static bool _playable(String word) {
    try {
      cleanWord(word);
      return true;
    } on IllegalAction {
      return false;
    }
  }

  Map<String, Object?> _startGuessing(
    Map<String, Object?> state,
    Map<String, Object?> pick, {
    bool custom = false,
  }) {
    final word = pick['word'] as String?;
    if (word == null) return state;
    final setter = state['setter'];
    return {
      ...state,
      'phase': 'guess',
      'word': word,
      'category': pick['category'],
      'custom': custom,
      'suggestion': null,
      'progress': {
        for (final p in _players(state))
          if (p != setter)
            p: {
              'letters': <Object?>[],
              'misses': 0,
              'solved': false,
              'out': false,
            },
      },
      'solvers': <Object?>[],
      'finished': false,
    };
  }

  Map<String, Object?> _afterGuess(
    Map<String, Object?> state,
    String playerId,
    Map<String, Object?> mine,
  ) {
    final word = state['word'] as String;
    final found = _list(mine['letters']).cast<String>().toSet();
    final solved =
        mine['solvedByWord'] == true || lettersIn(word).every(found.contains);
    var solvers = _list(state['solvers']);
    if (solved) {
      mine['solved'] = true;
      mine['order'] = solvers.length;
      solvers = [...solvers, playerId];
    } else if ((mine['misses'] as int? ?? 0) >= maxMisses) {
      mine['out'] = true;
    }
    final progress = {..._map(state['progress']), playerId: mine};
    final next = {...state, 'progress': progress, 'solvers': solvers};
    return _allDone(progress) ? {...next, 'finished': true} : next;
  }

  static bool _allDone(Map<String, Object?> progress) =>
      progress.values.every((v) {
        final m = _map(v);
        return m['solved'] == true || m['out'] == true;
      });

  Map<String, Object?> _endRound(
    Map<String, Object?> state, {
    required String result,
  }) {
    final setter = state['setter'] as String?;
    final progress = _map(state['progress']);
    final gains = <String, int>{};
    if (result != 'void') {
      var misses = 0;
      var anySolved = false;
      progress.forEach((p, v) {
        final m = _map(v);
        final n = m['misses'] as int? ?? 0;
        misses += n;
        if (m['solved'] == true) {
          anySolved = true;
          gains[p] = solvePoints(n, first: m['order'] == 0);
        }
      });
      if (setter != null && anySolved && misses > 0) {
        gains[setter] = min(misses, maxSetterPoints);
      }
    }
    final scores = _map(state['scores']);
    gains.forEach((p, g) {
      if (scores.containsKey(p)) scores[p] = (scores[p] as int? ?? 0) + g;
    });
    return {
      ...state,
      'phase': 'reveal',
      'result': result,
      'scores': scores,
      'gains': gains,
      'history': [
        ..._list(state['history']),
        {
          'setter': setter,
          'word': state['word'],
          'category': state['category'],
          'custom': state['custom'],
          'result': result,
          'progress': {
            for (final e in progress.entries)
              e.key: {
                'misses': _map(e.value)['misses'],
                'solved': _map(e.value)['solved'],
              },
          },
        },
      ],
    };
  }

  static bool _isLetter(int c) => c >= 0x41 && c <= 0x5A;

  static String _lettersOnly(String s) =>
      s.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');

  static String _letter(Object? raw) {
    if (raw is String && raw.length == 1) {
      final l = raw.toUpperCase();
      if (_isLetter(l.codeUnitAt(0))) return l;
    }
    throw const IllegalAction('Pick a letter from A to Z');
  }

  static List<String> _players(Map<String, Object?> state) =>
      (state['players'] as List).cast<String>();

  static List<Object?> _list(Object? value) =>
      value is List ? List<Object?>.of(value) : <Object?>[];

  static Map<String, Object?> _map(Object? value) =>
      value is Map ? Map<String, Object?>.from(value) : <String, Object?>{};
}
