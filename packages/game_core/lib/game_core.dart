/// Shared rules and protocol for Tavs.
///
/// Keep this package free of Flutter and dart:io imports so it compiles
/// everywhere: server, Android, iOS, desktop and web.
library;

export 'src/game.dart';
export 'src/games/bagh_chal_game.dart';
export 'src/games/hangman_game.dart';
export 'src/games/snakes_ladders_game.dart';
export 'src/games/counter_game.dart';
export 'src/games/in_sync_game.dart';
export 'src/games/in_sync_questions.dart';
export 'src/games/most_likely_to_game.dart';
export 'src/games/most_likely_to_prompts.dart';
export 'src/games/odd_one_out_game.dart';
export 'src/games/odd_one_out_words.dart';
export 'src/games/sketch_game.dart';
export 'src/games/sketch_words.dart';
export 'src/games/who_game.dart';
export 'src/games/who_people.dart';
export 'src/player.dart';
export 'src/protocol.dart';
