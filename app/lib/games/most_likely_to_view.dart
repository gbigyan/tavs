import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../audio/sfx.dart';
import '../net/game_client.dart';
import '../theme/brand.dart';
import '../widgets/confetti.dart';
import '../widgets/game_ui.dart';
import '../widgets/player_avatar.dart';
import 'group_lobby.dart';

/// Most Likely To: vote on a prompt, reveal the title, repeat, podium.
class MostLikelyToView extends StatelessWidget {
  const MostLikelyToView({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final game = _Mlt(client);
    final Widget page = switch (game.phase) {
      'vote' => _VotePage(game),
      'reveal' => _RevealPage(game),
      'done' => _ResultsPage(game),
      _ => _Lobby(game),
    };
    final celebrate = game.phase == 'done' ||
        (game.phase == 'reveal' && game.winners.isNotEmpty);
    return Stack(
      children: [
        Positioned.fill(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: KeyedSubtree(
                  key: ValueKey('${game.phase}-${game.round}'),
                  child: page,
                ),
              ),
            ),
          ),
        ),
        if (celebrate)
          Positioned.fill(
            child: ConfettiBurst(
              key: ValueKey('confetti-${game.phase}-${game.round}'),
              count: game.phase == 'done' ? 160 : 70,
              origin: const Alignment(0, -0.5),
            ),
          ),
      ],
    );
  }
}

class _Mlt {
  _Mlt(this.client);

  final GameClient client;

  Map<String, Object?> get state => client.state;
  String get phase => state['phase'] as String? ?? 'lobby';
  int get round => state['round'] as int? ?? 0;
  int get rounds => state['rounds'] as int? ?? MostLikelyToGame.defaultRounds;
  String get me => client.playerId ?? '';
  String get prompt => state['prompt'] as String? ?? '';

  List<String> get playerIds =>
      ((state['players'] as List?) ?? const []).cast<String>();
  List<String> get roundPlayers =>
      ((state['roundPlayers'] as List?) ?? const []).cast<String>();
  bool get inRound => roundPlayers.contains(me);

  PlayerInfo player(String id) => client.players.firstWhere(
        (p) => p.id == id,
        orElse: () => PlayerInfo(id: id, name: '?', connected: false),
      );
  String nameOf(String id) => player(id).name;

  List<String> get voted =>
      ((state['voted'] as List?) ?? const []).cast<String>();
  String? get myVote => state['myVote'] as String?;
  List<String> get winners =>
      ((state['winners'] as List?) ?? const []).cast<String>();

  Map<String, int> _ints(Object? m) => {
        for (final e in ((m as Map?) ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      };
  Map<String, int> get tally => _ints(state['tally']);
  Map<String, int> get scores => _ints(state['scores']);
  Map<String, int> get gains => _ints(state['gains']);

  List<Map<String, Object?>> get history => [
        for (final h in (state['history'] as List? ?? const []))
          if (h is Map) Map<String, Object?>.from(h),
      ];

  Duration get voteTime =>
      Duration(seconds: state['voteSeconds'] as int? ?? 25);
  DateTime? get endsAt => client.timerEndsAt;

  void send(Map<String, Object?> action) => client.sendAction(action);
}

class _Lobby extends StatefulWidget {
  const _Lobby(this.game);

  final _Mlt game;

  @override
  State<_Lobby> createState() => _LobbyState();
}

class _LobbyState extends State<_Lobby> {
  late int _rounds = widget.game.rounds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    return GroupLobby(
      client: game.client,
      title: 'Most Likely To',
      description: '"Who\'s most likely to miss their own flight?" Everyone '
          'votes in secret, then the titles are revealed. Score by reading '
          'the room.',
      minPlayers: const MostLikelyToGame().minPlayers,
      maxPlayers: const MostLikelyToGame().maxPlayers,
      onStart: () => game.send({'type': 'start', 'rounds': _rounds}),
      settings: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Prompts', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              for (final n in MostLikelyToGame.roundOptions)
                ButtonSegment(value: n, label: Text('$n')),
            ],
            selected: {_rounds},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _rounds = s.first),
          ),
        ],
      ),
    );
  }
}

/// "Prompt 3 of 10" and everyone's score.
class _Header extends StatelessWidget {
  const _Header({required this.game, this.timed = false});

  final _Mlt game;
  final bool timed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('Prompt ${game.round + 1} of ${game.rounds}',
                  style: Brand.display(theme.textTheme.labelLarge, 600)),
            ),
            const Spacer(),
            if (timed) CountdownText(endsAt: game.endsAt, total: game.voteTime),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final id in game.playerIds)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: PlayerChip(
                    id: id,
                    name: game.nameOf(id),
                    isMe: id == game.me,
                    dimmed: !game.player(id).connected,
                    trailing: Text('${game.scores[id] ?? 0}'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PromptCard extends StatelessWidget {
  const _PromptCard({required this.prompt});

  final String prompt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF97316), Color(0xFFEF4444)],
        ),
      ),
      child: Column(
        children: [
          Text('Who\'s most likely to…',
              style: Brand.display(theme.textTheme.titleMedium, 600)
                  ?.copyWith(color: Colors.white.withValues(alpha: 0.9))),
          const SizedBox(height: 6),
          Text(
            '$prompt?',
            textAlign: TextAlign.center,
            style: Brand.display(theme.textTheme.headlineMedium, 700)
                ?.copyWith(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _VotePage extends StatelessWidget {
  const _VotePage(this.game);

  final _Mlt game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final waiting = game.roundPlayers.where((id) => !game.voted.contains(id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PlayOnce(sound: Sound.turnStart),
        _Header(game: game, timed: true),
        const SizedBox(height: 14),
        PopIn(
          child: TimerRing(
            endsAt: game.endsAt,
            total: game.voteTime,
            radius: 28,
            ticks: game.inRound && game.myVote == null,
            child: _PromptCard(prompt: game.prompt),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          game.inRound
              ? 'Tap a player. It\'s anonymous!'
              : 'You\'re in from the next prompt.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            for (final (i, id) in game.playerIds.indexed)
              PopIn(
                delay: Duration(milliseconds: 60 * i),
                child: _PlayerPick(
                  game: game,
                  id: id,
                  selected: game.myVote == id,
                  onTap: game.inRound
                      ? () {
                          Sfx.play(Sound.vote);
                          game.send({'type': 'vote', 'target': id});
                        }
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          waiting.isEmpty
              ? 'Counting…'
              : 'Waiting for ${waiting.map(game.nameOf).join(', ')}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _PlayerPick extends StatelessWidget {
  const _PlayerPick({
    required this.game,
    required this.id,
    required this.selected,
    required this.onTap,
  });

  final _Mlt game;
  final String id;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = playerColor(id);
    final voted = game.voted.contains(id);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: selected ? 1.07 : 1,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 104,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.25)
                : theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: selected ? color : Colors.transparent, width: 2.5),
            boxShadow: selected
                ? [
                    BoxShadow(
                        color: color.withValues(alpha: 0.45), blurRadius: 16)
                  ]
                : null,
          ),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  PlayerAvatar(id: id, name: game.nameOf(id), size: 50),
                  if (voted)
                    Positioned(
                      right: -6,
                      bottom: -4,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: Brand.mint,
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: theme.colorScheme.surface, width: 2),
                        ),
                        child: const Icon(Icons.check,
                            size: 12, color: Colors.white),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(id == game.me ? 'You' : game.nameOf(id),
                  overflow: TextOverflow.ellipsis,
                  style: Brand.display(theme.textTheme.titleSmall, 600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RevealPage extends StatelessWidget {
  const _RevealPage(this.game);

  final _Mlt game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final winners = game.winners;
    final tally = game.tally;
    final most = tally.values.fold<int>(0, (a, b) => a > b ? a : b);
    final ranked = rankByScore(tally, game.playerIds)
        .where((id) => (tally[id] ?? 0) > 0)
        .toList();
    final gains = game.gains;
    final after = game.scores;
    final before = {
      for (final e in after.entries) e.key: e.value - (gains[e.key] ?? 0),
    };
    final iWon = winners.contains(game.me);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayOnce(
          sound: winners.isEmpty ? Sound.pop : Sound.reveal,
          buzz: iWon,
        ),
        _Header(game: game),
        const SizedBox(height: 14),
        Text('Most likely to ${game.prompt}…',
            textAlign: TextAlign.center,
            style: Brand.display(theme.textTheme.titleLarge, 600)),
        const SizedBox(height: 14),
        if (winners.isEmpty)
          Text('Nobody voted! 🙈',
              textAlign: TextAlign.center,
              style: Brand.display(theme.textTheme.headlineSmall, 700))
        else
          PopIn(
            delay: const Duration(milliseconds: 400),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 18,
              children: [
                for (final id in winners)
                  Column(
                    children: [
                      const Text('👑', style: TextStyle(fontSize: 30)),
                      PlayerAvatar(id: id, name: game.nameOf(id), size: 80),
                      const SizedBox(height: 6),
                      Text(id == game.me ? 'You!' : game.nameOf(id),
                          style: Brand.display(
                              theme.textTheme.headlineSmall, 700)),
                    ],
                  ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                for (final (i, id) in ranked.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        PlayerAvatar(id: id, name: game.nameOf(id), size: 28),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 70,
                          child: Text(id == game.me ? 'You' : game.nameOf(id),
                              overflow: TextOverflow.ellipsis),
                        ),
                        Expanded(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(
                                begin: 0,
                                end: most == 0 ? 0 : (tally[id] ?? 0) / most),
                            duration: Duration(milliseconds: 700 + 120 * i),
                            curve: Curves.easeOutBack,
                            builder: (context, v, _) => FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: v.clamp(0.04, 1.0),
                              child: Container(
                                height: 22,
                                decoration: BoxDecoration(
                                  color: playerColor(id),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('${tally[id]}',
                            style: Brand.display(
                                theme.textTheme.titleMedium, 700)),
                      ],
                    ),
                  ),
                if (ranked.isEmpty) const Text('No votes this time'),
              ],
            ),
          ),
        ),
        if ((gains[game.me] ?? 0) > 0) ...[
          const SizedBox(height: 10),
          PopIn(
            delay: const Duration(milliseconds: 900),
            child: Text('You read the room! +${gains[game.me]}',
                textAlign: TextAlign.center,
                style: Brand.display(theme.textTheme.titleMedium, 700)
                    ?.copyWith(color: Brand.mint)),
          ),
        ],
        const SizedBox(height: 14),
        Leaderboard(
          order: game.playerIds,
          before: before,
          after: after,
          me: game.me,
          nameOf: game.nameOf,
        ),
        const SizedBox(height: 16),
        NextButton(
          label:
              game.round + 1 >= game.rounds ? 'See the winners' : 'Next prompt',
          endsAt: game.endsAt,
          onPressed: () => game.send({'type': 'next', 'round': game.round}),
        ),
      ],
    );
  }
}

class _ResultsPage extends StatelessWidget {
  const _ResultsPage(this.game);

  final _Mlt game;

  @override
  Widget build(BuildContext context) {
    final titles = <String, List<String>>{};
    for (final h in game.history) {
      for (final w in (h['winners'] as List? ?? const [])) {
        titles.putIfAbsent(w as String, () => []).add(h['prompt'] as String);
      }
    }
    final awards = <Award>[];
    if (titles.isNotEmpty) {
      final top = titles.entries
          .reduce((a, b) => b.value.length > a.value.length ? b : a);
      awards.add(Award(
        emoji: '👑',
        title: 'Most titles',
        playerId: top.key,
        detail: '${top.value.length}, like "${top.value.first}"',
      ));
    }
    final scores = game.scores;
    if (scores.values.any((v) => v > 0)) {
      final reader = rankByScore(scores, game.playerIds).first;
      awards.add(Award(
        emoji: '🧠',
        title: 'Reads the room',
        playerId: reader,
        detail: 'Voted with the crowd ${scores[reader]} times',
      ));
    }
    return ResultsBoard(
      order: game.playerIds,
      scores: scores,
      me: game.me,
      nameOf: game.nameOf,
      awards: awards,
      subtitleOf: (id) {
        final t = titles[id] ?? const [];
        return t.isEmpty
            ? 'No titles'
            : '${t.length} ${t.length == 1 ? 'title' : 'titles'}: '
                'most likely to ${t.first}';
      },
      onPlayAgain: () => game.send({'type': 'start', 'rounds': game.rounds}),
    );
  }
}
