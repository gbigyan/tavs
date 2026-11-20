import 'dart:math';

import '../game.dart';
import 'sketch_words.dart';

/// Sketch It: one partner draws a random word while the other watches the
/// drawing appear live and guesses. The drawer marks the guess correct, or
/// the turn ends when the timer runs out. Roles swap every round.
///
/// Phases: `lobby` → `drawing` ⇄ `reveal` → `done` (→ `drawing` on replay).
///
/// Drawings are lists of strokes on a 1000×1000 canvas:
/// `{c: colour index, w: width index, p: [x0, y0, x1, y1, …]}`.
///
/// Actions (drawer unless noted):
/// - `{type: start}` from `lobby` or `done`, needs two players. Anyone.
/// - `{type: draw, s: [{i, c, w, p}, …]}` adds points. Segment `i` equal to
///   the stroke count starts a new stroke; the last index extends it.
///   Streamed: relayed to the guesser instead of a full update.
/// - `{type: undo}`, `{type: clear}`.
/// - `{type: skip}` swaps the word, only while the canvas is empty.
/// - `{type: guess, text}` from the guesser.
/// - `{type: correct}` ends the turn with a point.
/// - `{type: timeout, round}` from the host when time runs out.
/// - `{type: next, round}` from `reveal`. Anyone.
class SketchGame extends GameRules {
  const SketchGame({
    this.rounds = 6,
    this.turnTime = const Duration(seconds: 90),
    this.words = sketchWords,
  });

  /// Turns per game. Players take turns drawing, so keep it even.
  final int rounds;
  final Duration turnTime;
  final List<String> words;

  static const colorCount = 6;
  static const widthCount = 3;
  static const canvasSize = 1000;

  /// Coordinates allowed in one turn (two per point), so a runaway client
  /// cannot grow the room without limit.
  static const maxCoordinates = 40000;

  static const maxGuesses = 30;
  static const maxGuessLength = 40;

  @override
  String get id => 'sketch';

  @override
  String get displayName => 'Sketch It';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'phase': 'lobby',
        'players': List<String>.of(playerIds),
        'rounds': rounds,
        'turnSeconds': turnTime.inSeconds,
        'round': 0,
        'score': 0,
        'history': <Object?>[],
      };

  @override
  Map<String, Object?> apply(
    Map<String, Object?> state,
    String playerId,
    Map<String, Object?> action,
    Random random,
  ) {
    final phase = state['phase'];
    final type = action['type'];

    if (type == 'start') {
      if (phase == 'drawing' || phase == 'reveal') return state;
      if (_players(state).length < 2) {
        throw const IllegalAction('Waiting for your partner to join');
      }
      return _startTurn({
        ...state,
        'round': 0,
        'score': 0,
        'history': <Object?>[],
      }, random);
    }

    if (type == 'next') {
      if (phase != 'reveal' || action['round'] != state['round']) return state;
      final next = (state['round'] as int) + 1;
      if (next >= (state['rounds'] as int)) {
        return {...state, 'round': next, 'phase': 'done'};
      }
      return _startTurn({...state, 'round': next}, random);
    }

    if (type == 'timeout') {
      if (playerId != hostPlayerId ||
          phase != 'drawing' ||
          action['round'] != state['round']) {
        return state;
      }
      return _endTurn(state, correct: false);
    }

    // Everything else happens during a turn.
    if (phase != 'drawing') return state;
    final isDrawer = playerId == state['drawer'];

    if (type == 'guess') {
      if (isDrawer) throw const IllegalAction('You are drawing this round');
      if (!_players(state).contains(playerId)) return state;
      var text = (action['text'] as String? ?? '').trim();
      if (text.isEmpty) return state;
      if (text.length > maxGuessLength) {
        text = text.substring(0, maxGuessLength);
      }
      final guesses = [..._list(state['guesses']), text];
      return {
        ...state,
        'guesses': guesses.length > maxGuesses
            ? guesses.sublist(guesses.length - maxGuesses)
            : guesses,
      };
    }

    if (!isDrawer) throw const IllegalAction('Only the drawer can do that');

    switch (type) {
      case 'draw':
        return addSegments(state, action['s']);
      case 'undo':
        final strokes = _list(state['strokes']);
        if (strokes.isEmpty) return state;
        return {...state, 'strokes': strokes.sublist(0, strokes.length - 1)};
      case 'clear':
        return {...state, 'strokes': <Object?>[]};
      case 'skip':
        if (_list(state['strokes']).isNotEmpty) {
          throw const IllegalAction('Clear the drawing to get a new word');
        }
        return _withNewWord(state, random);
      case 'correct':
        return _endTurn(state, correct: true);
      default:
        throw IllegalAction('Unknown action: $type');
    }
  }

  @override
  bool isStreamed(Map<String, Object?> action) => action['type'] == 'draw';

  @override
  Map<String, Object?> applyStreamed(
    Map<String, Object?> view,
    String playerId,
    Map<String, Object?> action,
  ) {
    if (action['type'] != 'draw' ||
        view['phase'] != 'drawing' ||
        view['drawer'] != playerId) {
      return view;
    }
    return addSegments(view, action['s']);
  }

  @override
  GameTimer? timer(Map<String, Object?> state) {
    if (state['phase'] != 'drawing') return null;
    final round = state['round'];
    return GameTimer(
      key: 'turn:$round',
      after: turnTime,
      action: {'type': 'timeout', 'round': round},
    );
  }

  @override
  Map<String, Object?> playerJoined(
    Map<String, Object?> state,
    String playerId,
  ) {
    final players = _players(state);
    if (players.contains(playerId)) return state;
    return {
      ...state,
      'players': [...players, playerId],
    };
  }

  @override
  Map<String, Object?> playerLeft(Map<String, Object?> state, String playerId) {
    return {
      ...state,
      'players': [
        for (final p in _players(state))
          if (p != playerId) p,
      ],
      'phase': 'lobby',
      'strokes': <Object?>[],
      'guesses': <Object?>[],
    };
  }

  @override
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) {
    final view = <String, Object?>{...state}..remove('seen');
    if (state['phase'] == 'drawing' && state['drawer'] != playerId) {
      view.remove('word');
    }
    return view;
  }

  // -------------------------------------------------------------------------

  /// Adds the draw segments [raw] to [state]'s strokes. Shared by the host,
  /// the guesser's copy and the drawer's own copy, so all three agree.
  static Map<String, Object?> addSegments(
    Map<String, Object?> state,
    Object? raw,
  ) {
    if (raw is! List) return state;
    final strokes = _list(state['strokes']);
    var total = 0;
    for (final s in strokes) {
      total += ((s as Map)['p'] as List).length;
    }
    var changed = false;
    for (final seg in raw) {
      if (seg is! Map) continue;
      final i = seg['i'];
      final points = _cleanPoints(seg['p']);
      if (i is! int || points == null) continue;
      if (total + points.length > maxCoordinates) break;
      if (i == strokes.length) {
        final c = seg['c'];
        final w = seg['w'];
        strokes.add({
          'c': c is int && c >= 0 && c < colorCount ? c : 0,
          'w': w is int && w >= 0 && w < widthCount ? w : 1,
          'p': points,
        });
      } else if (i == strokes.length - 1 && i >= 0) {
        final last = Map<String, Object?>.from(strokes[i] as Map);
        last['p'] = [...(last['p'] as List), ...points];
        strokes[i] = last;
      } else {
        continue; // Out of order: drop it rather than corrupt the drawing.
      }
      total += points.length;
      changed = true;
    }
    return changed ? {...state, 'strokes': strokes} : state;
  }

  static List<int>? _cleanPoints(Object? raw) {
    if (raw is! List || raw.isEmpty || raw.length.isOdd) return null;
    final out = <int>[];
    for (final v in raw) {
      if (v is! int) return null;
      out.add(v.clamp(0, canvasSize));
    }
    return out;
  }

  Map<String, Object?> _startTurn(Map<String, Object?> state, Random random) {
    final players = _players(state);
    final round = state['round'] as int;
    return _withNewWord({
      ...state,
      'phase': 'drawing',
      'drawer': players[round % players.length],
      'strokes': <Object?>[],
      'guesses': <Object?>[],
      'result': null,
    }, random);
  }

  /// Picks a word this room has not drawn yet, starting over once the list
  /// is used up.
  Map<String, Object?> _withNewWord(Map<String, Object?> state, Random random) {
    var seen = _list(state['seen']).cast<int>().toSet();
    if (seen.length >= words.length) seen = {};
    final pool = [
      for (var i = 0; i < words.length; i++)
        if (!seen.contains(i)) i,
    ];
    final pick = pool[random.nextInt(pool.length)];
    return {
      ...state,
      'word': words[pick],
      'seen': [...seen, pick],
    };
  }

  Map<String, Object?> _endTurn(
    Map<String, Object?> state, {
    required bool correct,
  }) {
    return {
      ...state,
      'phase': 'reveal',
      'result': correct ? 'correct' : 'timeout',
      'score': (state['score'] as int) + (correct ? 1 : 0),
      'history': [
        ..._list(state['history']),
        {'word': state['word'], 'drawer': state['drawer'], 'correct': correct},
      ],
    };
  }

  static List<String> _players(Map<String, Object?> state) =>
      (state['players'] as List).cast<String>();

  static List<Object?> _list(Object? value) =>
      value is List ? List<Object?>.of(value) : <Object?>[];
}
