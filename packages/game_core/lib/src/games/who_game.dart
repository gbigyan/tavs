import 'dart:math';

import '../game.dart';
import 'who_people.dart';

/// Who Is It?: one partner holds a secret person, the other asks up to 20
/// yes/no questions and guesses. The holder answers each question and
/// marks the guess correct. Roles swap every turn.
///
/// Phases: `lobby` → `asking` ⇄ `reveal` → `done` (→ `asking` on replay).
///
/// The holder gets a random famous person, and before the first answer can
/// swap it for another (`skip`) or type anyone they like (`custom`).
/// Questions can be typed or asked out loud on a call; either way the
/// holder's answer is what uses one up.
///
/// Actions (holder unless noted):
/// - `{type: start}` from `lobby` or `done`. Anyone.
/// - `{type: skip}`, `{type: custom, name}` before the first answer.
/// - `{type: ask, text}` from the guesser: shows a typed question.
/// - `{type: answer, a: yes|no|maybe}` answers it and uses a question.
/// - `{type: undo}` takes back the last answer.
/// - `{type: guess, text}` from the guesser.
/// - `{type: correct}` ends the turn with a point.
/// - `{type: end}` ends it without one: the guesser giving up, or the
///   holder once the questions have run out.
/// - `{type: next, round}` from `reveal`. Anyone.
class WhoGame extends GameRules {
  const WhoGame({
    this.rounds = 6,
    this.maxQuestions = 20,
    this.people = whoPeople,
  });

  final int rounds;
  final int maxQuestions;
  final List<String> people;

  static const answers = ['yes', 'no', 'maybe'];
  static const maxNameLength = 40;
  static const maxTextLength = 80;
  static const maxGuesses = 30;

  @override
  String get id => 'who_is_it';

  @override
  String get displayName => 'Who Is It?';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'phase': 'lobby',
        'players': List<String>.of(playerIds),
        'rounds': rounds,
        'maxQuestions': maxQuestions,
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
      if (phase == 'asking' || phase == 'reveal') return state;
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

    if (phase != 'asking' || !_players(state).contains(playerId)) return state;
    final isHolder = playerId == state['holder'];
    final log = _list(state['log']);
    final left = (state['maxQuestions'] as int) - log.length;

    // The guesser's moves.
    if (!isHolder) {
      switch (type) {
        case 'ask':
          if (left <= 0) {
            throw const IllegalAction('No questions left. Make a guess!');
          }
          final text = _clean(action['text'], maxTextLength);
          if (text == null) return state;
          return {...state, 'pending': text};
        case 'guess':
          final text = _clean(action['text'], maxTextLength);
          if (text == null) return state;
          final guesses = [..._list(state['guesses']), text];
          return {
            ...state,
            'guesses': guesses.length > maxGuesses
                ? guesses.sublist(guesses.length - maxGuesses)
                : guesses,
          };
        case 'end':
          return _endTurn(state, correct: false);
        default:
          throw const IllegalAction(
              'Only the one holding the person can do that');
      }
    }

    // The holder's moves.
    switch (type) {
      case 'answer':
        final a = action['a'];
        if (!answers.contains(a)) {
          throw const IllegalAction('Answer yes, no or sort of');
        }
        if (left <= 0) return state;
        return {
          ...state,
          'log': [
            ...log,
            {'q': state['pending'], 'a': a},
          ],
          'pending': null,
        };
      case 'undo':
        if (log.isEmpty) return state;
        return {...state, 'log': log.sublist(0, log.length - 1)};
      case 'skip':
        _mustBeFresh(log);
        return _withRandomPerson(state, random);
      case 'custom':
        _mustBeFresh(log);
        final name = _clean(action['name'], maxNameLength);
        if (name == null) throw const IllegalAction('Type a name');
        return {...state, 'person': name, 'custom': true};
      case 'correct':
        return _endTurn(state, correct: true);
      case 'end':
        if (left > 0) {
          throw const IllegalAction('They still have questions left');
        }
        return _endTurn(state, correct: false);
      default:
        throw IllegalAction('Unknown action: $type');
    }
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
    };
  }

  @override
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) {
    final view = <String, Object?>{...state}..remove('seen');
    if (state['phase'] == 'asking' && state['holder'] != playerId) {
      view
        ..remove('person')
        ..remove('custom');
    }
    return view;
  }

  // -------------------------------------------------------------------------

  void _mustBeFresh(List<Object?> log) {
    if (log.isNotEmpty) {
      throw const IllegalAction('You can only change the person '
          'before the first answer');
    }
  }

  Map<String, Object?> _startTurn(Map<String, Object?> state, Random random) {
    final players = _players(state);
    final round = state['round'] as int;
    return _withRandomPerson({
      ...state,
      'phase': 'asking',
      'holder': players[round % players.length],
      'log': <Object?>[],
      'pending': null,
      'guesses': <Object?>[],
      'result': null,
    }, random);
  }

  /// Picks someone this room has not had yet, starting over once the list
  /// is used up.
  Map<String, Object?> _withRandomPerson(
    Map<String, Object?> state,
    Random random,
  ) {
    var seen = _list(state['seen']).cast<int>().toSet();
    if (seen.length >= people.length) seen = {};
    final pool = [
      for (var i = 0; i < people.length; i++)
        if (!seen.contains(i)) i,
    ];
    final pick = pool[random.nextInt(pool.length)];
    return {
      ...state,
      'person': people[pick],
      'custom': false,
      'seen': [...seen, pick],
    };
  }

  Map<String, Object?> _endTurn(
    Map<String, Object?> state, {
    required bool correct,
  }) {
    final questions = _list(state['log']).length;
    return {
      ...state,
      'phase': 'reveal',
      'result': correct ? 'correct' : 'missed',
      'pending': null,
      'score': (state['score'] as int) + (correct ? 1 : 0),
      'history': [
        ..._list(state['history']),
        {
          'person': state['person'],
          'holder': state['holder'],
          'correct': correct,
          'questions': questions,
        },
      ],
    };
  }

  static String? _clean(Object? raw, int maxLength) {
    if (raw is! String) return null;
    final text = raw.trim();
    if (text.isEmpty) return null;
    return text.length > maxLength ? text.substring(0, maxLength) : text;
  }

  static List<String> _players(Map<String, Object?> state) =>
      (state['players'] as List).cast<String>();

  static List<Object?> _list(Object? value) =>
      value is List ? List<Object?>.of(value) : <Object?>[];
}
