import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:game_core/game_core.dart';

import '../net/game_client.dart';
import '../net/server_url.dart';

/// In Sync: lobby → question → reveal → … → results.
///
/// Everything shown comes from the host's view of the room, so the
/// partner's answer only appears once both have answered.
class InSyncView extends StatelessWidget {
  const InSyncView({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final game = _Game(client);
    final Widget page = switch (game.phase) {
      'question' => _QuestionPage(game),
      'reveal' => _RevealPage(game),
      'done' => _ResultsPage(game),
      _ => _LobbyPage(game),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: KeyedSubtree(
              key: ValueKey('${game.phase}-${game.round}'),
              child: page,
            ),
          ),
        ),
      ),
    );
  }
}

/// Typed reads over the raw state map.
class _Game {
  _Game(this.client);

  final GameClient client;

  Map<String, Object?> get _s => client.state;
  String get phase => _s['phase'] as String? ?? 'lobby';
  int get round => _s['round'] as int? ?? 0;
  int get rounds => _s['rounds'] as int? ?? 10;
  int get score => _s['score'] as int? ?? 0;
  int get streak => _s['streak'] as int? ?? 0;
  int get bestStreak => _s['bestStreak'] as int? ?? 0;
  bool get isLastRound => round + 1 >= rounds;

  String get me => client.playerId ?? '';

  List<String> get playerIds =>
      (_s['players'] as List? ?? const []).cast<String>();

  PlayerInfo? get partner {
    for (final p in client.players) {
      if (p.id != me && playerIds.contains(p.id)) return p;
    }
    return null;
  }

  String get partnerName => partner?.name ?? 'your partner';

  String nameOf(String id) {
    if (id == me) return 'You';
    for (final p in client.players) {
      if (p.id == id) return p.name;
    }
    return '?';
  }

  Map<String, Object?> get _question =>
      Map<String, Object?>.from(_s['question'] as Map? ?? const {});
  String get prompt => _question['prompt'] as String? ?? '';
  List<String> get choices =>
      (_question['choices'] as List? ?? const []).cast<String>();
  bool get personal => _question['personal'] as bool? ?? false;

  Map<String, Object?> get answers =>
      Map<String, Object?>.from(_s['answers'] as Map? ?? const {});
  int? get myAnswer => answers[me] as int?;
  bool get partnerAnswered =>
      ((_s['answered'] as List?) ?? const []).contains(partner?.id);

  /// What [player]'s answer says, with "Me"/"You" turned into names so both
  /// partners read the same thing.
  String answerText(String player, int choice) {
    if (personal && choice <= 1) {
      final other = playerIds.firstWhere((p) => p != player, orElse: () => '');
      final target = choice == 0 ? player : other;
      return target == me ? 'Me' : nameOf(target);
    }
    return choice < choices.length ? choices[choice] : '?';
  }

  List<Map<String, Object?>> get history => [
        for (final h in (_s['history'] as List? ?? const []))
          Map<String, Object?>.from(h as Map),
      ];

  bool get lastWasMatch => history.isNotEmpty && history.last['match'] == true;

  void send(Map<String, Object?> action) => client.sendAction(action);
}

// ---------------------------------------------------------------------------
// Lobby
// ---------------------------------------------------------------------------

class _LobbyPage extends StatelessWidget {
  const _LobbyPage(this.game);

  final _Game game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = game.client.code ?? '';
    final partner = game.partner;
    final ready = partner != null && partner.connected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('In Sync',
            textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text(
          'Answer ${game.rounds} questions privately. '
          'Pick the same answer as your partner to score.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text('Room code', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                SelectableText(
                  code,
                  style: theme.textTheme.displayMedium
                      ?.copyWith(letterSpacing: 8, fontWeight: FontWeight.w600),
                ),
                if (kIsWeb) ...[
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: inviteLink(code)));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Invite link copied. '
                                  'Send it to your partner.')),
                        );
                      }
                    },
                    icon: const Icon(Icons.link),
                    label: const Text('Copy invite link'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        ListTile(
          leading: const Icon(Icons.person),
          title: Text('${game.client.players.firstWhere(
                (p) => p.id == game.me,
                orElse: () =>
                    const PlayerInfo(id: '', name: 'You', connected: true),
              ).name} (you)'),
        ),
        ListTile(
          leading: partner == null
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(Icons.favorite,
                  color: partner.connected
                      ? theme.colorScheme.primary
                      : theme.disabledColor),
          title: Text(partner == null
              ? 'Waiting for your partner to join…'
              : partner.connected
                  ? partner.name
                  : '${partner.name} (reconnecting…)'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: ready ? () => game.send({'type': 'start'}) : null,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          child: Text(ready ? 'Start' : 'Start when your partner is here'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Question
// ---------------------------------------------------------------------------

class _QuestionPage extends StatelessWidget {
  const _QuestionPage(this.game);

  final _Game game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mine = game.myAnswer;
    final partner = game.partner;

    final String status;
    if (partner != null && !partner.connected) {
      status = '${partner.name} lost connection. Waiting for them…';
    } else if (game.partnerAnswered && mine == null) {
      status = '${game.partnerName} has answered. Your turn!';
    } else if (game.partnerAnswered) {
      status = 'Revealing…';
    } else if (mine != null) {
      status = 'Waiting for ${game.partnerName}. '
          'You can still change your answer.';
    } else {
      status = '${game.partnerName} is thinking…';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ScoreBar(game),
        const SizedBox(height: 32),
        Text(game.prompt,
            textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 28),
        for (var i = 0; i < game.choices.length; i++) ...[
          _ChoiceButton(
            label: game.choices[i],
            selected: mine == i,
            onTap: () => game.send({'type': 'answer', 'choice': i}),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              game.partnerAnswered ? Icons.check_circle : Icons.more_horiz,
              size: 18,
              color: game.partnerAnswered
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(status,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ),
          ],
        ),
      ],
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 56)),
      textStyle:
          WidgetStatePropertyAll(Theme.of(context).textTheme.titleMedium),
    );
    final child = Text(label, textAlign: TextAlign.center);
    return selected
        ? FilledButton(onPressed: onTap, style: style, child: child)
        : OutlinedButton(onPressed: onTap, style: style, child: child);
  }
}

// ---------------------------------------------------------------------------
// Reveal
// ---------------------------------------------------------------------------

class _RevealPage extends StatelessWidget {
  const _RevealPage(this.game);

  final _Game game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final match = game.lastWasMatch;
    final answers = game.answers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ScoreBar(game),
        const SizedBox(height: 24),
        Text(game.prompt,
            textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        const SizedBox(height: 24),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 450),
          curve: Curves.elasticOut,
          builder: (context, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: Column(
            children: [
              Text(match ? '💞' : '🤔', style: const TextStyle(fontSize: 64)),
              Text(
                match ? 'In sync!' : 'Not quite…',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: match ? theme.colorScheme.primary : null,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (match && game.streak >= 2)
                Text('${game.streak} in a row 🔥',
                    style: theme.textTheme.titleMedium),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            for (final id in [
              game.me,
              ...game.playerIds.where((p) => p != game.me),
            ])
              if (answers[id] is int)
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(game.nameOf(id),
                              style: theme.textTheme.labelLarge),
                          const SizedBox(height: 6),
                          Text(
                            game.answerText(id, answers[id] as int),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => game.send({'type': 'next', 'round': game.round}),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          child: Text(game.isLastRound ? 'See results' : 'Next question'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Results
// ---------------------------------------------------------------------------

class _ResultsPage extends StatelessWidget {
  const _ResultsPage(this.game);

  final _Game game;

  static (String, String) _verdict(int score, int rounds) {
    final ratio = rounds == 0 ? 0 : score / rounds;
    if (ratio >= 0.9) return ('🔮', 'Telepathic');
    if (ratio >= 0.7) return ('💞', 'Totally in sync');
    if (ratio >= 0.4) return ('😊', 'Getting there');
    return ('🧲', 'Opposites attract');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (emoji, verdict) = _verdict(game.score, game.rounds);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(emoji,
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 64)),
        Text(verdict,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          'You matched on ${game.score} of ${game.rounds}'
          '${game.bestStreak >= 2 ? ' · best streak ${game.bestStreak}' : ''}',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 24),
        Card(
          child: Column(
            children: [
              for (final h in game.history)
                ListTile(
                  dense: true,
                  leading: Icon(
                    h['match'] == true ? Icons.favorite : Icons.close,
                    color: h['match'] == true
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                  ),
                  title: Text(_promptFor(h['question'])),
                ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => game.send({'type': 'start'}),
          icon: const Icon(Icons.replay),
          label: const Text('Play again'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        ),
      ],
    );
  }

  String _promptFor(Object? id) =>
      id is int && id >= 0 && id < inSyncQuestions.length
          ? inSyncQuestions[id].prompt
          : '';
}

// ---------------------------------------------------------------------------

class _ScoreBar extends StatelessWidget {
  const _ScoreBar(this.game);

  final _Game game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Question ${game.round + 1} of ${game.rounds}',
                style: theme.textTheme.labelLarge),
            Text(
              'Matches ${game.score}'
              '${game.streak >= 2 ? '  🔥${game.streak}' : ''}',
              style: theme.textTheme.labelLarge,
            ),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: (game.round + (game.phase == 'reveal' ? 1 : 0)) / game.rounds,
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    );
  }
}
