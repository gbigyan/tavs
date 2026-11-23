import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

/// How each game is presented: on the home page, invites and room titles.
class GameInfo {
  const GameInfo({
    required this.id,
    required this.emoji,
    required this.colors,
    required this.pitch,
    required this.minutes,
    this.origin,
  });

  final String id;
  final String emoji;

  /// The card's gradient, top-left to bottom-right.
  final List<Color> colors;
  final String pitch;

  /// Rough length of a game, for the card's badge.
  final String minutes;

  /// Where a traditional game comes from, e.g. "Nepal". Shown as a badge.
  final String? origin;

  GameRules? get rules => games[id];
  String get name => rules?.displayName ?? id;

  /// "2–8 players", or "2 players" for games with a fixed count.
  String get players {
    final r = rules;
    if (r == null) return '';
    return r.minPlayers == r.maxPlayers
        ? '${r.minPlayers} players'
        : '${r.minPlayers}–${r.maxPlayers} players';
  }
}

/// Every game on offer, in the order the home page shows them. Entries for
/// games the server does not know (yet) are skipped by [availableGames].
const gameInfos = [
  GameInfo(
    id: 'sketch',
    emoji: '🎨',
    colors: [Color(0xFF7C3AED), Color(0xFFDB2777)],
    pitch: 'Draw a secret word while everyone races to guess it.',
    minutes: '15–30 min',
  ),
  GameInfo(
    id: 'odd_one_out',
    emoji: '🕵️',
    colors: [Color(0xFF0EA5E9), Color(0xFF6366F1)],
    pitch: 'Everyone knows the word but one. Give clues, find the faker.',
    minutes: '10–20 min',
  ),
  GameInfo(
    id: 'most_likely_to',
    emoji: '👉',
    colors: [Color(0xFFF97316), Color(0xFFEF4444)],
    pitch: 'Who is most likely to… ? Vote on your friends, then reveal.',
    minutes: '10 min',
  ),
  GameInfo(
    id: 'hangman',
    emoji: '🎈',
    colors: [Color(0xFF06B6D4), Color(0xFF8B5CF6)],
    pitch: 'Set a secret word; everyone guesses at once. '
        'Each miss lets air out of your balloon.',
    minutes: '10–20 min',
  ),
  GameInfo(
    id: 'in_sync',
    emoji: '💞',
    colors: [Color(0xFFEC4899), Color(0xFFA855F7)],
    pitch: 'Answer the same questions apart. How in sync are you two?',
    minutes: '10 min',
  ),
  GameInfo(
    id: 'who_is_it',
    emoji: '🔎',
    colors: [Color(0xFF14B8A6), Color(0xFF22C55E)],
    pitch: 'Become someone secret. 20 yes/no questions to crack who.',
    minutes: '15 min',
  ),
  GameInfo(
    id: 'snakes_ladders',
    emoji: '🐍',
    colors: [Color(0xFF65A30D), Color(0xFF0891B2)],
    pitch: 'Climb the ladders, dodge the snakes, race to 100. '
        'Born in India as Moksha Patam.',
    minutes: '10–20 min',
    origin: 'India',
  ),
  GameInfo(
    id: 'bagh_chal',
    emoji: '🐯',
    colors: [Color(0xFFF59E0B), Color(0xFF15803D)],
    pitch: 'Four tigers hunt, twenty goats try to trap them. '
        'A classic from Nepal.',
    minutes: '10–15 min',
    origin: 'Nepal',
  ),
];

List<GameInfo> get availableGames => [
      for (final g in gameInfos)
        if (games.containsKey(g.id)) g
    ];

GameInfo? gameInfo(String? id) {
  for (final g in gameInfos) {
    if (g.id == id) return g;
  }
  return null;
}
