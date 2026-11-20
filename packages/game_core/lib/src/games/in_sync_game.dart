import 'dart:math';

import '../game.dart';
import 'in_sync_questions.dart';

/// In Sync: two partners answer the same question privately, then both
/// answers are revealed together. Matching answers score a point.
///
/// Phases: `lobby` → `question` ⇄ `reveal` → `done` (→ `question` on replay).
///
/// Actions:
/// - `{type: start}` from `lobby` or `done`, needs two players.
/// - `{type: answer, choice: int}` in `question`. You can change your mind
///   until your partner has also answered.
/// - `{type: next, round: int}` in `reveal`. [round] is the round being
///   left, so two quick taps from both players only advance once.
class InSyncGame extends GameRules {
  const InSyncGame({this.rounds = 10, this.questions = inSyncQuestions});

  /// Questions per game.
  final int rounds;
  final List<InSyncQuestion> questions;

  @override
  String get id => 'in_sync';

  @override
  String get displayName => 'In Sync';

  @override
  int get minPlayers => 2;

  @override
  int get maxPlayers => 2;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) => {
        'phase': 'lobby',
        'players': List<String>.of(playerIds),
        'rounds': min(rounds, questions.length),
        'round': 0,
        'deck': <int>[],
        'answers': <String, Object?>{},
        'score': 0,
        'streak': 0,
        'bestStreak': 0,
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
    switch (action['type']) {
      case 'start':
        // A second "start" from the partner arrives after the game began.
        if (phase == 'question' || phase == 'reveal') return state;
        if (_players(state).length < 2) {
          throw const IllegalAction('Waiting for your partner to join');
        }
        return _newGame(state, random);

      case 'answer':
        if (phase != 'question') return state;
        if (!_players(state).contains(playerId)) {
          throw const IllegalAction('You are not playing this round');
        }
        final choice = action['choice'];
        final question = questions[_currentQuestion(state)];
        if (choice is! int || choice < 0 || choice >= question.choices.length) {
          throw const IllegalAction('Pick one of the answers');
        }
        final answers = Map<String, Object?>.of(_answers(state))
          ..[playerId] = choice;
        if (answers.length < _players(state).length) {
          return {...state, 'answers': answers};
        }
        return _reveal(state, answers);

      case 'next':
        if (phase != 'reveal' || action['round'] != state['round']) {
          return state;
        }
        final next = (state['round'] as int) + 1;
        return {
          ...state,
          'round': next,
          'answers': <String, Object?>{},
          'phase': next >= (state['rounds'] as int) ? 'done' : 'question',
        };

      default:
        throw IllegalAction('Unknown action: ${action['type']}');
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
    // Back to the lobby so the one left behind can invite someone new.
    return {
      ...state,
      'players': [
        for (final p in _players(state))
          if (p != playerId) p,
      ],
      'phase': 'lobby',
      'answers': <String, Object?>{},
    };
  }

  @override
  Map<String, Object?> viewFor(Map<String, Object?> state, String playerId) {
    final answers = _answers(state);
    final view = <String, Object?>{...state}
      ..remove('deck')
      ..remove('seen');
    if (state['phase'] == 'question' || state['phase'] == 'reveal') {
      final id = _currentQuestion(state);
      view['question'] = {'id': id, ...questions[id].toJson()};
    }
    if (state['phase'] == 'question') {
      // Who has answered is public; what they answered is not.
      view['answered'] = answers.keys.toList();
      view['answers'] = {
        if (answers.containsKey(playerId)) playerId: answers[playerId],
      };
    }
    return view;
  }

  // -------------------------------------------------------------------------

  Map<String, Object?> _newGame(Map<String, Object?> state, Random random) {
    // Questions are drawn at random, skipping ones this room has already
    // played, so replays feel fresh until the whole bank is used up.
    final count = min(rounds, questions.length);
    var seen = ((state['seen'] as List?) ?? const []).cast<int>().toSet();
    var pool = [
      for (var i = 0; i < questions.length; i++)
        if (!seen.contains(i)) i,
    ];
    if (pool.length < count) {
      seen = {};
      pool = List<int>.generate(questions.length, (i) => i);
    }
    pool.shuffle(random);
    final deck = pool.take(count).toList();
    return {
      ...state,
      'seen': [...seen, ...deck],
      'phase': 'question',
      'rounds': count,
      'round': 0,
      'deck': deck,
      'answers': <String, Object?>{},
      'score': 0,
      'streak': 0,
      'bestStreak': 0,
      'history': <Object?>[],
    };
  }

  Map<String, Object?> _reveal(
    Map<String, Object?> state,
    Map<String, Object?> answers,
  ) {
    final question = questions[_currentQuestion(state)];
    final players = _players(state);
    // For personal questions, "Me" from one partner equals "You" from the
    // other, so compare what each answer points to.
    Object? meaning(String player, int choice) {
      if (!question.personal || choice > 1) return choice;
      if (choice == 0) return 'player:$player';
      final other = players.firstWhere((p) => p != player, orElse: () => '');
      return 'player:$other';
    }

    final match = {
          for (final e in answers.entries) meaning(e.key, e.value as int)
        }.length ==
        1;
    final streak = match ? (state['streak'] as int) + 1 : 0;
    return {
      ...state,
      'phase': 'reveal',
      'answers': answers,
      'score': (state['score'] as int) + (match ? 1 : 0),
      'streak': streak,
      'bestStreak': max(streak, state['bestStreak'] as int),
      'history': [
        ...(state['history'] as List),
        {
          'question': _currentQuestion(state),
          'answers': answers,
          'match': match,
        },
      ],
    };
  }

  int _currentQuestion(Map<String, Object?> state) =>
      (state['deck'] as List)[state['round'] as int] as int;

  List<String> _players(Map<String, Object?> state) =>
      (state['players'] as List).cast<String>();

  Map<String, Object?> _answers(Map<String, Object?> state) =>
      Map<String, Object?>.from(state['answers'] as Map);
}
