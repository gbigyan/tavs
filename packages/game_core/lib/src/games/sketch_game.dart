import 'dart:math';

import '../game.dart';
import 'sketch_words.dart';

/// Sketch It: players take turns drawing a random word while everyone else
/// watches it appear live and guesses. The drawer marks who got it first;
/// faster guesses score more for the guesser and the drawer alike. Otherwise the
/// turn ends when the timer runs out.
///
/// Phases: `lobby` → `drawing` ⇄ `reveal` → `done` (→ `drawing` on replay).
///
/// Turns go round the players in join order until everyone has drawn
/// `turnsEach` times. Someone who joins mid-game is added to the rotation;
/// if the drawer leaves, their turn is skipped. Fewer than two players
/// sends the room back to the lobby.
///
/// Drawings are lists of strokes on a 1000×1000 canvas:
/// `{c: colour index, w: width index, p: [x0, y0, x1, y1, …]}`.
///
/// Actions (drawer unless noted):
/// - `{type: start, turnsEach?}` from `lobby` or `done`. Anyone.
/// - `{type: draw, s: [{i, c, w, p}, …]}` adds points. Segment `i` equal to
///   the stroke count starts a new stroke; the last index extends it.
///   Streamed: relayed to the others instead of a full update.
/// - `{type: undo}`, `{type: clear}`.
/// - `{type: skip}` swaps the word, only while the canvas is empty, and
///   restarts the turn's clock.
/// - `{type: guess, text}` from a guesser. Typing the word itself ends the
///   turn at once and scores the guesser, as if the drawer had picked them.
/// - `{type: correct, by}` ends the turn: [by] guessed it first.
/// - `{type: timeout, round}` from the host when time runs out.
/// - `{type: next, round}` from `reveal`. Anyone, or the host after a pause.
/// - `{type: restart}` from the room's host (the longest-seated player):
///   start over mid-game, so players who joined late start even.
/// - `{type: keepPlaying}` from the host: dismiss the restart offer.
class SketchGame extends GameRules {
  const SketchGame({
    this.turnTime = const Duration(seconds: 90),
    this.revealTime = const Duration(seconds: 10),
    this.words = sketchWords,
  });

  final Duration turnTime;

  /// How long the answer shows before the next turn starts by itself.
  final Duration revealTime;
  final List<String> words;

  /// Choices offered for how many times each player draws.
  static const turnsEachOptions = [3, 5, 7];
  static const defaultTurnsEach = 5;

  /// Points for the first correct guess: [maxGuessPoints] within
  /// [fullPointsFor] of the start, sliding down to [minGuessPoints] at the
  /// buzzer. The drawer gets half of that, rounded up ([drawerPointsFor]):
  /// drawing slowly to shrink the guessers' points costs the drawer too.
  static const maxGuessPoints = 10;
  static const minGuessPoints = 3;

  /// The drawer's share when a guess of [guessPoints] lands: +5 for the
  /// fastest guess, +2 at the buzzer.
  static int drawerPointsFor(int guessPoints) => (guessPoints + 1) ~/ 2;
  static const fullPointsFor = Duration(seconds: 15);

  /// Pen colours, by index. The last one is the eraser: it paints in the
  /// canvas colour, so erasing works with undo like any other stroke.
  static const colorCount = 13;
  static const eraserColor = colorCount - 1;
  static const widthCount = 3;
  static const canvasSize = 1000;

  /// Coordinates allowed in one turn (two per point), so a runaway client
  /// cannot grow the room without limit. Generous: rubbing things out with
  /// the eraser uses a lot of points.
  static const maxCoordinates = 120000;

  static const maxGuesses = 40;
  static const maxGuessLength = 40;

  @override
  String get id => 'sketch';

  @override
  String get displayName => 'Sketch It';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 8;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'phase': 'lobby',
        'players': List<String>.of(playerIds),
        'turnsEach': defaultTurnsEach,
        'turnSeconds': turnTime.inSeconds,
        'round': 0,
        'scores': <String, Object?>{for (final p in playerIds) p: 0},
        'drawCounts': <String, Object?>{},
        'closeCounts': <String, Object?>{},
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
      final players = _players(state);
      if (players.length < 2) {
        throw const IllegalAction('Waiting for at least one more player');
      }
      final requested = action['turnsEach'];
      final turnsEach = requested is int && requested >= 1 && requested <= 10
          ? requested
          : state['turnsEach'] as int? ?? defaultTurnsEach;
      return _startTurn({
        ...state,
        'turnsEach': turnsEach,
        'round': 0,
        'lateJoiners': <Object?>[],
        'scores': <String, Object?>{for (final p in players) p: 0},
        'drawCounts': <String, Object?>{},
        'closeCounts': <String, Object?>{},
        'history': <Object?>[],
        'drawer': null,
      }, random);
    }

    if (type == 'restart' || type == 'keepPlaying') {
      final players = _players(state);
      if (players.isEmpty || players.first != playerId) {
        throw const IllegalAction('Only the host can do that');
      }
      if (type == 'keepPlaying') {
        return {...state, 'lateJoiners': <Object?>[]};
      }
      if (phase != 'drawing' && phase != 'reveal') return state;
      if (players.length < 2) {
        throw const IllegalAction('Waiting for at least one more player');
      }
      // A new round number, so the old turn's timer and any late "next"
      // taps cannot touch the new game.
      return _startTurn({
        ...state,
        'round': (state['round'] as int? ?? 0) + 1,
        'scores': <String, Object?>{for (final p in players) p: 0},
        'drawCounts': <String, Object?>{},
        'closeCounts': <String, Object?>{},
        'history': <Object?>[],
        'drawer': null,
        'lateJoiners': <Object?>[],
      }, random);
    }

    if (type == 'next') {
      if (phase != 'reveal' || action['round'] != state['round']) return state;
      return _startTurn({
        ...state,
        'round': (state['round'] as int) + 1,
      }, random);
    }

    if (type == 'timeout') {
      if (playerId != hostPlayerId ||
          phase != 'drawing' ||
          action['round'] != state['round']) {
        return state;
      }
      return _endTurn(state, result: 'timeout');
    }

    // Everything else happens during a turn.
    if (phase != 'drawing' || !_players(state).contains(playerId)) {
      return state;
    }
    final isDrawer = playerId == state['drawer'];

    if (type == 'guess') {
      if (isDrawer) throw const IllegalAction('You are drawing this turn');
      var text = (action['text'] as String? ?? '').trim();
      if (text.isEmpty) return state;
      if (matchesWord(text, state['word'] as String? ?? '')) {
        // Never shown to the others: it would give the word away.
        final left = action[timerLeftKey];
        return _endTurn(
          state,
          result: 'correct',
          winner: playerId,
          points:
              guessPoints(left is int ? Duration(milliseconds: left) : null),
        );
      }
      if (text.length > maxGuessLength) {
        text = text.substring(0, maxGuessLength);
      }
      if (isCloseGuess(text, state['word'] as String? ?? '')) {
        // Only the guesser hears "so close"; showing it to everyone would
        // give the word away.
        final close = _map(state['close'])..[playerId] = text;
        final counts = _map(state['closeCounts']);
        counts[playerId] = (counts[playerId] as int? ?? 0) + 1;
        return {...state, 'close': close, 'closeCounts': counts};
      }
      final guesses = [
        ..._list(state['guesses']),
        {'by': playerId, 'text': text},
      ];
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
        // A new word comes with a fresh clock: the turn timer's key
        // changes, so the host restarts it.
        return _withNewWord({
          ...state,
          'skips': (state['skips'] as int? ?? 0) + 1,
        }, random);
      case 'correct':
        final by = action['by'];
        if (by is! String || by == playerId || !_players(state).contains(by)) {
          throw const IllegalAction('Pick who guessed it');
        }
        final left = action[timerLeftKey];
        return _endTurn(
          state,
          result: 'correct',
          winner: by,
          points:
              guessPoints(left is int ? Duration(milliseconds: left) : null),
        );
      default:
        throw IllegalAction('Unknown action: $type');
    }
  }

  /// Whether a typed [guess] is [word], forgiving capitals, spaces,
  /// hyphens and punctuation, a leading "a", "an" or "the", and a plural.
  static bool matchesWord(String guess, String word) {
    String norm(String s) {
      var t = s.toLowerCase().trim();
      t = t.replaceFirst(RegExp(r'^(a|an|the)\s+'), '');
      return t.replaceAll(RegExp(r'[^a-z0-9]'), '');
    }

    final g = norm(guess);
    final w = norm(word);
    if (g.isEmpty || w.isEmpty) return false;
    return g == w ||
        g == '${w}s' ||
        g == '${w}es' ||
        w == '${g}s' ||
        w == '${g}es';
  }

  /// Whether a typed [guess] is nearly [word]: one letter off (two for
  /// long words), or one word of a two-word answer ("teddy" for "Teddy
  /// bear"). An exact match is not "close"; see [matchesWord].
  static bool isCloseGuess(String guess, String word) {
    if (matchesWord(guess, word)) return false;
    String norm(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final g = norm(guess);
    final w = norm(word);
    if (g.length < 3 || w.length < 3) return false;
    final parts = word.toLowerCase().split(RegExp(r'\s+')).map(norm);
    if (parts.length > 1 && parts.contains(g)) return true;
    final allowed = w.length >= 8 ? 2 : (w.length >= 4 ? 1 : 0);
    return allowed > 0 && _distance(g, w, allowed) <= allowed;
  }

  /// Edit distance between [a] and [b], giving up above [limit].
  static int _distance(String a, String b, int limit) {
    if ((a.length - b.length).abs() > limit) return limit + 1;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost]
            .reduce((x, y) => x < y ? x : y);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  /// Points for a correct guess made with [left] on the clock (null when
  /// unknown, which counts as instant).
  int guessPoints(Duration? left) {
    if (left == null) return maxGuessPoints;
    final elapsed = turnTime - left;
    if (elapsed <= fullPointsFor) return maxGuessPoints;
    final slide = turnTime - fullPointsFor;
    if (slide <= Duration.zero) return minGuessPoints;
    final fraction =
        ((elapsed - fullPointsFor).inMilliseconds / slide.inMilliseconds)
            .clamp(0.0, 1.0);
    return (maxGuessPoints - (maxGuessPoints - minGuessPoints) * fraction)
        .round();
  }

  @override
  bool isStreamed(Map<String, Object?> action) => action['type'] == 'draw';

  @override
  Set<String> get heavyKeys => const {'strokes'};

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
    final round = state['round'];
    return switch (state['phase']) {
      'drawing' => GameTimer(
          key: 'turn:$round:${state['skips'] ?? 0}',
          after: turnTime,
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
    // A newcomer joins the rotation with no turns drawn yet. Mid-game, the
    // host is offered a restart so everyone starts even.
    final midGame = state['phase'] == 'drawing' || state['phase'] == 'reveal';
    return {
      ...state,
      'players': [...players, playerId],
      'scores': {..._map(state['scores']), playerId: 0},
      if (midGame) 'lateJoiners': [..._list(state['lateJoiners']), playerId],
    };
  }

  @override
  Map<String, Object?> playerLeft(Map<String, Object?> state, String playerId) {
    final players = [
      for (final p in _players(state))
        if (p != playerId) p,
    ];
    final next = {
      ...state,
      'players': players,
      'lateJoiners': [
        for (final p in _list(state['lateJoiners']))
          if (p != playerId) p,
      ],
    };
    if (players.length < 2) {
      return {
        ...next,
        'phase': 'lobby',
        'drawer': null,
        'strokes': <Object?>[],
        'guesses': <Object?>[],
      };
    }
    // The drawer left mid-turn: nobody can finish that drawing.
    if (state['phase'] == 'drawing' && state['drawer'] == playerId) {
      return _endTurn(next, result: 'skipped');
    }
    return next;
  }

  @override
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) {
    final view = <String, Object?>{...state}..remove('seen');
    if (state['phase'] == 'drawing' && state['drawer'] != playerId) {
      view.remove('word');
    }
    // Each guesser only sees their own near miss.
    final close = _map(state['close']);
    view['close'] = {
      if (close.containsKey(playerId)) playerId: close[playerId],
    };
    return view;
  }

  // -------------------------------------------------------------------------

  /// Adds the draw segments [raw] to [state]'s strokes. Shared by the host,
  /// the guessers' copies and the drawer's own copy, so all agree.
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

  /// The next player in join order, after the last drawer, who still has
  /// turns left; null when everyone has drawn their share.
  static String? nextDrawer(Map<String, Object?> state) {
    final players = _players(state);
    if (players.isEmpty) return null;
    final counts = _map(state['drawCounts']);
    final turnsEach = state['turnsEach'] as int? ?? defaultTurnsEach;
    final last = players.indexOf(state['drawer'] as String? ?? '');
    for (var step = 1; step <= players.length; step++) {
      final p = players[(last + step) % players.length];
      if ((counts[p] as int? ?? 0) < turnsEach) return p;
    }
    return null;
  }

  /// Turns played so far (including the current one) and the total, for
  /// "Turn 4 of 15". Both count only the players still here.
  static (int, int) turnProgress(Map<String, Object?> state) {
    final players = _players(state);
    final counts = _map(state['drawCounts']);
    final turnsEach = state['turnsEach'] as int? ?? defaultTurnsEach;
    final played =
        players.fold<int>(0, (sum, p) => sum + (counts[p] as int? ?? 0));
    return (played, players.length * turnsEach);
  }

  Map<String, Object?> _startTurn(Map<String, Object?> state, Random random) {
    final drawer = nextDrawer(state);
    if (drawer == null) {
      return {...state, 'phase': 'done', 'drawer': null};
    }
    final counts = _map(state['drawCounts']);
    return _withNewWord({
      ...state,
      'phase': 'drawing',
      'drawer': drawer,
      'drawCounts': {...counts, drawer: (counts[drawer] as int? ?? 0) + 1},
      'strokes': <Object?>[],
      'guesses': <Object?>[],
      'result': null,
      'winner': null,
      'points': 0,
      'skips': 0,
      'close': <String, Object?>{},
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
    required String result,
    String? winner,
    int points = 0,
  }) {
    final drawer = state['drawer'] as String?;
    final scores = _map(state['scores']);
    final gotIt = winner != null;
    if (gotIt) {
      scores[winner] = (scores[winner] as int? ?? 0) + points;
      if (drawer != null && scores.containsKey(drawer)) {
        scores[drawer] =
            (scores[drawer] as int? ?? 0) + drawerPointsFor(points);
      }
    }
    return {
      ...state,
      'phase': 'reveal',
      'result': result,
      'winner': winner,
      'points': gotIt ? points : 0,
      'drawerPoints': gotIt ? drawerPointsFor(points) : 0,
      'scores': scores,
      'history': [
        ..._list(state['history']),
        {
          'word': state['word'],
          'drawer': drawer,
          'winner': winner,
          'points': gotIt ? points : 0,
        },
      ],
    };
  }

  static List<String> _players(Map<String, Object?> state) =>
      (state['players'] as List).cast<String>();

  static List<Object?> _list(Object? value) =>
      value is List ? List<Object?>.of(value) : <Object?>[];

  static Map<String, Object?> _map(Object? value) =>
      value is Map ? Map<String, Object?>.from(value) : <String, Object?>{};
}
