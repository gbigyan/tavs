import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../net/game_client.dart';
import 'partner_lobby.dart';

/// Who Is It?: lobby → asking → reveal → … → results.
class WhoView extends StatelessWidget {
  const WhoView({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final game = _Who(client);
    final Widget page = switch (game.phase) {
      'asking' => game.isHolder ? _HolderPage(game) : _GuesserPage(game),
      'reveal' => _RevealPage(game),
      'done' => _ResultsPage(game),
      _ => PartnerLobby(
          client: client,
          title: 'Who Is It?',
          description: 'Take turns: one of you secretly becomes someone, the '
              'other has ${game.maxQuestions} yes/no questions to work out '
              'who.',
        ),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: KeyedSubtree(
            key: ValueKey('${game.phase}-${game.round}-${game.isHolder}'),
            child: page,
          ),
        ),
      ),
    );
  }
}

/// Typed reads over the raw state map.
class _Who {
  _Who(this.client);

  final GameClient client;

  Map<String, Object?> get _s => client.state;
  String get phase => _s['phase'] as String? ?? 'lobby';
  int get round => _s['round'] as int? ?? 0;
  int get rounds => _s['rounds'] as int? ?? 6;
  int get score => _s['score'] as int? ?? 0;
  int get maxQuestions => _s['maxQuestions'] as int? ?? 20;
  bool get isLastRound => round + 1 >= rounds;

  String get me => client.playerId ?? '';
  String get holder => _s['holder'] as String? ?? '';
  bool get isHolder => holder.isNotEmpty && holder == me;
  String? get person => _s['person'] as String?;
  bool get custom => _s['custom'] as bool? ?? false;
  String? get pending => _s['pending'] as String?;
  String? get result => _s['result'] as String?;

  List<Map<String, Object?>> get log => [
        for (final e in (_s['log'] as List? ?? const []))
          Map<String, Object?>.from(e as Map),
      ];
  int get questionsLeft => maxQuestions - log.length;

  List<String> get guesses =>
      ((_s['guesses'] as List?) ?? const []).cast<String>();

  List<Map<String, Object?>> get history => [
        for (final h in (_s['history'] as List? ?? const []))
          Map<String, Object?>.from(h as Map),
      ];

  PlayerInfo? get partner => partnerOf(client);
  String get partnerName => partner?.name ?? 'Your partner';

  String nameOf(String id) {
    if (id == me) return 'You';
    for (final p in client.players) {
      if (p.id == id) return p.name;
    }
    return '?';
  }

  String get nextHolder {
    final players = ((_s['players'] as List?) ?? const []).cast<String>();
    if (players.isEmpty) return '';
    return players[(round + 1) % players.length];
  }

  void send(Map<String, Object?> action) => client.sendAction(action);
}

// ---------------------------------------------------------------------------
// The holder: knows the person, answers questions
// ---------------------------------------------------------------------------

class _HolderPage extends StatelessWidget {
  const _HolderPage(this.game);

  final _Who game;

  Future<void> _typeOwn(BuildContext context) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Type your own person'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: WhoGame.maxNameLength,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'Anyone: famous, a friend, family…',
          ),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Use this'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name != null && name.trim().isNotEmpty) {
      game.send({'type': 'custom', 'name': name});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fresh = game.log.isEmpty;
    final left = game.questionsLeft;
    final pending = game.pending;
    final partner = game.partnerName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TurnHeader(game),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Column(
              children: [
                Text(game.custom ? 'Your own pick' : 'You are',
                    style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                Text(
                  game.person ?? '…',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
                if (fresh) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: () => game.send({'type': 'skip'}),
                        icon: const Icon(Icons.shuffle, size: 18),
                        label: const Text('New person'),
                      ),
                      TextButton.icon(
                        onPressed: () => _typeOwn(context),
                        icon: const Icon(Icons.edit, size: 18),
                        label: const Text('Type my own'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          left <= 0
              ? '$partner is out of questions. Waiting for a final guess.'
              : pending != null
                  ? '$partner asks:'
                  : '$partner can type a question or ask it out loud. '
                      'Answer it here:',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (pending != null && left > 0) ...[
          const SizedBox(height: 6),
          Text('“$pending”',
              textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (a, label) in const [
              ('yes', 'Yes'),
              ('maybe', 'Sort of'),
              ('no', 'No'),
            ]) ...[
              if (a != 'yes') const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: left > 0
                      ? () => game.send({'type': 'answer', 'a': a})
                      : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 52),
                    backgroundColor: _answerColor(theme, a),
                    foregroundColor: _answerOnColor(theme, a),
                  ),
                  child: Text(label),
                ),
              ),
            ],
          ],
        ),
        if (!fresh)
          Align(
            child: TextButton.icon(
              onPressed: () => game.send({'type': 'undo'}),
              icon: const Icon(Icons.undo, size: 18),
              label: const Text('Undo last answer'),
            ),
          ),
        const SizedBox(height: 8),
        _GuessStrip(
          guesses: game.guesses,
          emptyText: '$partner\'s typed guesses show up here',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => game.send({'type': 'correct'}),
          icon: const Icon(Icons.check),
          label: Text('$partner got it!'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        ),
        if (left <= 0) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => game.send({'type': 'end'}),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Not it. Reveal who I am'),
          ),
        ],
        const SizedBox(height: 20),
        _QuestionLog(game),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// The guesser: asks and guesses
// ---------------------------------------------------------------------------

class _GuesserPage extends StatefulWidget {
  const _GuesserPage(this.game);

  final _Who game;

  @override
  State<_GuesserPage> createState() => _GuesserPageState();
}

class _GuesserPageState extends State<_GuesserPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send(String type) {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    widget.game.send({'type': type, 'text': text});
    _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final theme = Theme.of(context);
    final holder = game.nameOf(game.holder);
    final left = game.questionsLeft;
    final canAsk = left > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TurnHeader(game),
        const SizedBox(height: 20),
        Text('Who is $holder?',
            textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 6),
        Text(
          canAsk
              ? 'Ask yes/no questions out loud or type them. '
                  'Guess whenever you think you know.'
              : 'Out of questions. Make your final guess!',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: canAsk
                ? theme.colorScheme.onSurfaceVariant
                : theme.colorScheme.error,
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          focusNode: _focus,
          maxLength: WhoGame.maxTextLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: canAsk ? 'Are they a real person?' : 'Your final guess',
            border: const OutlineInputBorder(),
            counterText: '',
          ),
          onSubmitted: (_) => _send(canAsk ? 'ask' : 'guess'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: canAsk ? () => _send('ask') : null,
                icon: const Icon(Icons.help_outline),
                label: const Text('Ask'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _send('guess'),
                icon: const Icon(Icons.lightbulb_outline),
                label: const Text('Guess'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              ),
            ),
          ],
        ),
        if (game.pending != null && canAsk) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text('Waiting for $holder to answer “${game.pending}”',
                    style: theme.textTheme.bodyMedium),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        _GuessStrip(
          guesses: game.guesses,
          emptyText: '$holder marks it when you get it right',
        ),
        const SizedBox(height: 16),
        _QuestionLog(game),
        const SizedBox(height: 8),
        Align(
          child: TextButton(
            onPressed: () => game.send({'type': 'end'}),
            child: const Text('Give up and reveal'),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------

// Fixed colours, so yes/no read the same in light and dark mode and never
// look like the pink theme buttons.
Color _answerColor(ThemeData theme, String a) => switch (a) {
      'yes' => const Color(0xFF2E7D32),
      'no' => const Color(0xFFC62828),
      _ => const Color(0xFFB26A00),
    };

Color _answerOnColor(ThemeData theme, String a) => Colors.white;

String _answerLabel(String a) => switch (a) {
      'yes' => 'Yes',
      'no' => 'No',
      _ => 'Sort of',
    };

class _TurnHeader extends StatelessWidget {
  const _TurnHeader(this.game);

  final _Who game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = game.questionsLeft;
    final partner = game.partner;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Turn ${game.round + 1} of ${game.rounds}',
                style: theme.textTheme.labelLarge),
            const SizedBox(width: 12),
            Text('Score ${game.score}', style: theme.textTheme.labelLarge),
            const Spacer(),
            Text(
              '$left of ${game.maxQuestions} questions left',
              style: theme.textTheme.labelLarge?.copyWith(
                color: left <= 3 ? theme.colorScheme.error : null,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: game.maxQuestions == 0 ? 0 : left / game.maxQuestions,
          borderRadius: BorderRadius.circular(4),
        ),
        if (partner != null && !partner.connected)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${partner.name} lost connection. Waiting for them…',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error)),
          ),
      ],
    );
  }
}

/// Every answered question, newest first.
class _QuestionLog extends StatelessWidget {
  const _QuestionLog(this.game);

  final _Who game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final log = game.log;
    if (log.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Column(
        children: [
          for (var i = log.length - 1; i >= 0; i--)
            ListTile(
              dense: true,
              leading: Text('${i + 1}', style: theme.textTheme.labelLarge),
              title: Text(
                log[i]['q'] as String? ?? 'Asked out loud',
                style: log[i]['q'] == null
                    ? TextStyle(
                        fontStyle: FontStyle.italic,
                        color: theme.colorScheme.onSurfaceVariant)
                    : null,
              ),
              trailing: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _answerColor(theme, log[i]['a'] as String? ?? ''),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _answerLabel(log[i]['a'] as String? ?? ''),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: _answerOnColor(theme, log[i]['a'] as String? ?? ''),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The most recent typed guesses, newest first.
class _GuessStrip extends StatelessWidget {
  const _GuessStrip({required this.guesses, required this.emptyText});

  final List<String> guesses;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (guesses.isEmpty) {
      return Text(emptyText,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant));
    }
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final g in guesses.reversed.take(6))
          Chip(
            avatar: const Icon(Icons.lightbulb_outline, size: 16),
            label: Text(g),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Reveal and results
// ---------------------------------------------------------------------------

class _RevealPage extends StatelessWidget {
  const _RevealPage(this.game);

  final _Who game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final correct = game.result == 'correct';
    final asked = game.log.length;
    final guesser = game.isHolder ? game.partnerName : 'You';
    final next = game.nextHolder;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Turn ${game.round + 1} of ${game.rounds} · Score ${game.score}',
            textAlign: TextAlign.center, style: theme.textTheme.labelLarge),
        const SizedBox(height: 16),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 450),
          curve: Curves.elasticOut,
          builder: (context, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: Column(
            children: [
              Text(correct ? '🕵️' : '🤷',
                  style: const TextStyle(fontSize: 56)),
              Text(
                correct
                    ? '$guesser got it in $asked '
                        '${asked == 1 ? 'question' : 'questions'}!'
                    : 'Not this time',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: correct ? theme.colorScheme.primary : null,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: game.isHolder ? 'You were ' : 'It was '),
            TextSpan(
              text: game.person ?? '?',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ]),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        _QuestionLog(game),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => game.send({'type': 'next', 'round': game.round}),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          child: Text(game.isLastRound
              ? 'See results'
              : next == game.me
                  ? 'Next: your turn to pick'
                  : 'Next: ${game.nameOf(next)} picks'),
        ),
      ],
    );
  }
}

class _ResultsPage extends StatelessWidget {
  const _ResultsPage(this.game);

  final _Who game;

  static (String, String) _verdict(int score, int rounds) {
    final ratio = rounds == 0 ? 0 : score / rounds;
    if (ratio >= 0.99) return ('🔎', 'Master detectives');
    if (ratio >= 0.6) return ('🕵️', 'Sharp minds');
    if (ratio >= 0.3) return ('🤔', 'On the case');
    return ('🎭', 'Masters of disguise');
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
        Text('You worked out ${game.score} of ${game.rounds}',
            textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        const SizedBox(height: 24),
        Card(
          child: Column(
            children: [
              for (final h in game.history)
                ListTile(
                  dense: true,
                  leading: Icon(
                    h['correct'] == true ? Icons.check_circle : Icons.close,
                    color: h['correct'] == true
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                  ),
                  title: Text(h['person'] as String? ?? ''),
                  subtitle: Text(
                      'picked by ${game.nameOf(h['holder'] as String? ?? '')}'),
                  trailing: Text(
                      h['correct'] == true ? '${h['questions']} Qs' : 'missed'),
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
}
