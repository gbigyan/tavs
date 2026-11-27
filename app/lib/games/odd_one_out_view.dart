import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../audio/sfx.dart';
import '../net/game_client.dart';
import '../theme/brand.dart';
import '../widgets/confetti.dart';
import '../widgets/game_ui.dart';
import '../widgets/player_avatar.dart';
import 'group_lobby.dart';

/// Odd One Out: clues → vote → (last-chance guess) → reveal, round after
/// round, then the podium.
class OddOneOutView extends StatelessWidget {
  const OddOneOutView({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final game = _Odd(client);
    final Widget page = switch (game.phase) {
      'clues' => _CluesPage(game),
      'vote' => _VotePage(game),
      'guess' => _GuessPage(game),
      'reveal' => _RevealPage(game),
      'done' => _ResultsPage(game),
      _ => _Lobby(game),
    };
    final celebrate = game.phase == 'done' ||
        (game.phase == 'reveal' && game.result == 'caught');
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
              count: game.phase == 'done' ? 160 : 90,
            ),
          ),
      ],
    );
  }
}

/// Typed reads over the raw state map.
class _Odd {
  _Odd(this.client);

  final GameClient client;

  Map<String, Object?> get state => client.state;
  String get phase => state['phase'] as String? ?? 'lobby';
  int get round => state['round'] as int? ?? 0;
  int get rounds => state['rounds'] as int? ?? OddOneOutGame.defaultRounds;

  /// The categories this game draws from; empty means all.
  List<String> get chosen =>
      ((state['chosen'] as List?) ?? const []).cast<String>();
  String get me => client.playerId ?? '';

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

  String get category => state['category'] as String? ?? '';
  String? get word => state['word'] as String?;
  bool get youAreOutsider => state['youAreOutsider'] as bool? ?? false;

  List<String> get clueOrder =>
      ((state['clueOrder'] as List?) ?? const []).cast<String>();
  int get clueIndex => state['clueIndex'] as int? ?? 0;
  String? get currentGiver =>
      clueIndex < clueOrder.length ? clueOrder[clueIndex] : null;

  /// Clues given so far, by player.
  Map<String, String> get clues => {
        for (final c in (state['clues'] as List? ?? const []))
          if (c is Map) c['by'] as String: c['text'] as String? ?? '',
      };

  List<String> get voted =>
      ((state['voted'] as List?) ?? const []).cast<String>();

  /// Votes: only your own until the reveal, then everyone's.
  Map<String, String> get votes => {
        for (final e in ((state['votes'] as Map?) ?? const {}).entries)
          e.key as String: e.value as String,
      };

  String? get outsider =>
      state['outsider'] as String? ?? state['caught'] as String?;
  String? get result => state['result'] as String?;
  String? get outsiderGuess => state['outsiderGuess'] as String?;

  Map<String, int> _ints(Object? m) => {
        for (final e in ((m as Map?) ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      };
  Map<String, int> get scores => _ints(state['scores']);
  Map<String, int> get gains => _ints(state['gains']);

  List<Map<String, Object?>> get history => [
        for (final h in (state['history'] as List? ?? const []))
          if (h is Map) Map<String, Object?>.from(h),
      ];

  Duration seconds(String key, int fallback) =>
      Duration(seconds: state[key] as int? ?? fallback);

  DateTime? get endsAt => client.timerEndsAt;

  void send(Map<String, Object?> action) => client.sendAction(action);
}

// ---------------------------------------------------------------------------
// Lobby
// ---------------------------------------------------------------------------

class _Lobby extends StatefulWidget {
  const _Lobby(this.game);

  final _Odd game;

  @override
  State<_Lobby> createState() => _LobbyState();
}

class _LobbyState extends State<_Lobby> {
  late int _rounds = widget.game.rounds;

  /// The categories to play; empty means all of them.
  late Set<String> _chosen = widget.game.chosen.toSet();

  Future<void> _pickCategories() async {
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _CategoryPicker(chosen: _chosen),
    );
    if (picked != null) setState(() => _chosen = picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    final total = oddOneOutCategories.length;
    final summary = _chosen.isEmpty || _chosen.length == total
        ? 'All $total categories'
        : _chosen.length == 1
            ? _chosen.first
            : '${_chosen.length} of $total categories';
    return GroupLobby(
      client: game.client,
      title: 'Odd One Out',
      description: 'Everyone gets the same secret word, except one player '
          'who only knows the category. Give a clue each, then vote out the '
          'faker before they figure out the word.',
      minPlayers: const OddOneOutGame().minPlayers,
      maxPlayers: const OddOneOutGame().maxPlayers,
      onStart: () => game.send({
        'type': 'start',
        'rounds': _rounds,
        if (_chosen.isNotEmpty && _chosen.length < total)
          'categories': _chosen.toList(),
      }),
      settings: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Rounds', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              for (final n in OddOneOutGame.roundOptions)
                ButtonSegment(value: n, label: Text('$n')),
            ],
            selected: {_rounds},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _rounds = s.first),
          ),
          const SizedBox(height: 16),
          Text('Categories', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.category_outlined),
              title: Text(summary),
              subtitle: const Text('Tap to pick packs or single categories'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _pickCategories,
            ),
          ),
        ],
      ),
    );
  }
}

/// Choose categories, a pack at a time or one by one. Returns the chosen
/// names (empty for all) when closed with "Done".
class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({required this.chosen});

  final Set<String> chosen;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  static final _all = {for (final c in oddOneOutCategories) c.name};

  /// Working selection; starts with everything when nothing was chosen.
  late final Set<String> _on =
      widget.chosen.isEmpty ? {..._all} : {...widget.chosen};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Pick categories',
                        style: Brand.display(theme.textTheme.titleLarge, 700)),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _on.addAll(_all)),
                    child: const Text('All'),
                  ),
                  TextButton(
                    onPressed: () => setState(_on.clear),
                    child: const Text('None'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                children: [
                  for (final pack in oddOneOutPacks) ...[
                    _PackHeader(
                      name: pack.name,
                      on: pack.categories.where(_on.contains).length,
                      of: pack.categories.length,
                      onToggle: (all) => setState(() => all
                          ? _on.addAll(pack.categories)
                          : _on.removeAll(pack.categories)),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final name in pack.categories)
                          FilterChip(
                            label: Text(name),
                            selected: _on.contains(name),
                            onSelected: (yes) => setState(
                                () => yes ? _on.add(name) : _on.remove(name)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: FilledButton(
                onPressed: _on.isEmpty
                    ? null
                    : () => Navigator.pop(
                        context, _on.length == _all.length ? <String>{} : _on),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
                child: Text(_on.isEmpty
                    ? 'Pick at least one'
                    : 'Done · ${_on.length} '
                        '${_on.length == 1 ? 'category' : 'categories'}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pack's name with a checkbox that turns its whole pack on or off.
class _PackHeader extends StatelessWidget {
  const _PackHeader({
    required this.name,
    required this.on,
    required this.of,
    required this.onToggle,
  });

  final String name;
  final int on;
  final int of;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => onToggle(on < of),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Checkbox(
              tristate: true,
              value: on == of ? true : (on == 0 ? false : null),
              onChanged: (_) => onToggle(on < of),
            ),
            Expanded(
              child: Text(name,
                  style: Brand.display(theme.textTheme.titleMedium, 700)),
            ),
            Text('$on/$of',
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces for a round
// ---------------------------------------------------------------------------

/// Round number, phase timer and everyone's score.
class _RoundHeader extends StatelessWidget {
  const _RoundHeader({required this.game, this.total});

  final _Odd game;

  /// The current phase's length, to show its countdown.
  final Duration? total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scores = game.scores;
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
              child: Text('Round ${game.round + 1} of ${game.rounds}',
                  style: Brand.display(theme.textTheme.labelLarge, 600)),
            ),
            const Spacer(),
            if (total != null)
              CountdownText(endsAt: game.endsAt, total: total!),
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
                    trailing: Text('${scores[id] ?? 0}'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What you know this round: the word, or that you are the odd one out.
class _SecretCard extends StatelessWidget {
  const _SecretCard({required this.game, this.compact = false});

  final _Odd game;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!game.inRound) {
      return _Panel(
        colors: const [Color(0xFF475569), Color(0xFF334155)],
        child: Text(
            'You joined mid-round. Watch this one; you\'re in from '
            'the next round.',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(color: Colors.white)),
      );
    }
    final odd = game.youAreOutsider;
    return _Panel(
      colors: odd
          ? const [Color(0xFFFF6B6B), Color(0xFFDB2777)]
          : const [Color(0xFF7C3AED), Color(0xFF4F46E5)],
      child: Column(
        children: [
          if (!compact)
            Text(odd ? '🕵️' : '🤫', style: const TextStyle(fontSize: 40)),
          Text(
            odd ? 'You\'re the Odd One Out!' : 'The secret word',
            style: Brand.display(theme.textTheme.titleMedium, 600)
                ?.copyWith(color: Colors.white.withValues(alpha: 0.9)),
          ),
          const SizedBox(height: 2),
          Text(
            odd ? game.category : (game.word ?? '…'),
            textAlign: TextAlign.center,
            style: Brand.display(
                    compact
                        ? theme.textTheme.headlineSmall
                        : theme.textTheme.displaySmall,
                    700)
                ?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 2),
          Text(
            odd
                ? 'That\'s the category. Blend in, and work out the word '
                    'from the clues.'
                : 'Category: ${game.category}. Don\'t make it too obvious!',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: Colors.white.withValues(alpha: 0.85)),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.colors, required this.child});

  final List<Color> colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// Clues
// ---------------------------------------------------------------------------

class _CluesPage extends StatefulWidget {
  const _CluesPage(this.game);

  final _Odd game;

  @override
  State<_CluesPage> createState() => _CluesPageState();
}

class _CluesPageState extends State<_CluesPage> {
  final _clue = TextEditingController();
  int _seenClues = 0;
  String? _seenGiver;

  @override
  void initState() {
    super.initState();
    Sfx.play(Sound.turnStart);
    _seenClues = widget.game.clues.length;
    _seenGiver = widget.game.currentGiver;
  }

  @override
  void didUpdateWidget(_CluesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final game = widget.game;
    if (game.clues.length > _seenClues) Sfx.play(Sound.pop);
    if (game.currentGiver != _seenGiver && game.currentGiver == game.me) {
      Sfx.play(Sound.turnStart);
      Sfx.buzz(60);
    }
    _seenClues = game.clues.length;
    _seenGiver = game.currentGiver;
  }

  @override
  void dispose() {
    _clue.dispose();
    super.dispose();
  }

  void _send() {
    final text = _clue.text.trim();
    if (text.isEmpty) return;
    widget.game.send({'type': 'clue', 'text': text});
    _clue.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    final clues = game.clues;
    final giver = game.currentGiver;
    final myTurn = giver == game.me;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RoundHeader(game: game, total: game.seconds('clueSeconds', 30)),
        const SizedBox(height: 14),
        _SecretCard(game: game),
        const SizedBox(height: 18),
        Text('Clues', style: Brand.display(theme.textTheme.titleLarge, 600)),
        const SizedBox(height: 8),
        for (final id in game.clueOrder)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _ClueRow(
              game: game,
              id: id,
              clue: clues[id],
              active: id == giver,
            ),
          ),
        const SizedBox(height: 8),
        if (myTurn) ...[
          PopIn(
            child: Text('Your turn! One quick clue:',
                style: Brand.display(theme.textTheme.titleMedium, 600)
                    ?.copyWith(color: theme.colorScheme.primary)),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _clue,
                  autofocus: true,
                  maxLength: OddOneOutGame.maxClueLength,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: game.youAreOutsider
                        ? 'Something that fits ${game.category.toLowerCase()}'
                        : 'A hint, without saying the word',
                    prefixIcon: const Icon(Icons.chat_bubble_outline),
                    counterText: '',
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _send,
                iconSize: 26,
                icon: const Icon(Icons.send_rounded),
                tooltip: 'Give clue',
              ),
            ],
          ),
        ] else if (giver != null)
          Text('${game.nameOf(giver)} is thinking of a clue…',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

class _ClueRow extends StatelessWidget {
  const _ClueRow({
    required this.game,
    required this.id,
    required this.clue,
    required this.active,
  });

  final _Odd game;
  final String id;
  final String? clue;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = playerColor(id);
    final row = AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: active
            ? color.withValues(alpha: 0.18)
            : theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: active ? color : Colors.transparent, width: 2),
      ),
      child: Row(
        children: [
          PlayerAvatar(id: id, name: game.nameOf(id), size: 34),
          const SizedBox(width: 10),
          SizedBox(
            width: 84,
            child: Text(id == game.me ? 'You' : game.nameOf(id),
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall),
          ),
          Expanded(
            child: clue == null
                ? Text(active ? 'thinking…' : '',
                    style: theme.textTheme.bodyMedium?.copyWith(
                        fontStyle: FontStyle.italic,
                        color: theme.colorScheme.onSurfaceVariant))
                : PopIn(
                    key: ValueKey(clue),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(clue!,
                            style:
                                Brand.display(theme.textTheme.titleSmall, 600)
                                    ?.copyWith(color: Colors.white)),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
    if (!active) return row;
    return TimerRing(
      endsAt: game.endsAt,
      total: game.seconds('clueSeconds', 30),
      radius: 20,
      thickness: 3,
      ticks: id == game.me,
      child: row,
    );
  }
}

// ---------------------------------------------------------------------------
// Vote
// ---------------------------------------------------------------------------

class _VotePage extends StatelessWidget {
  const _VotePage(this.game);

  final _Odd game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final myVote = game.votes[game.me];
    final candidates = game.roundPlayers.where((id) => id != game.me).toList();
    final waiting = game.roundPlayers.where((id) => !game.voted.contains(id));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PlayOnce(sound: Sound.reveal),
        _RoundHeader(game: game, total: game.seconds('voteSeconds', 45)),
        const SizedBox(height: 14),
        _SecretCard(game: game, compact: true),
        const SizedBox(height: 18),
        Text(
          game.youAreOutsider
              ? 'Vote too, so you don\'t stand out!'
              : 'Who\'s the Odd One Out?',
          textAlign: TextAlign.center,
          style: Brand.display(theme.textTheme.headlineSmall, 700),
        ),
        const SizedBox(height: 4),
        Text(
          game.inRound
              ? 'Tap a player. You can change your vote until everyone has '
                  'voted.'
              : 'You\'re watching this round.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            for (final (i, id) in candidates.indexed)
              PopIn(
                delay: Duration(milliseconds: 70 * i),
                child: _SuspectCard(
                  game: game,
                  id: id,
                  selected: myVote == id,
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
        const SizedBox(height: 16),
        Text(
          waiting.isEmpty
              ? 'Counting the votes…'
              : 'Waiting for ${waiting.map(game.nameOf).join(', ')}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _SuspectCard extends StatelessWidget {
  const _SuspectCard({
    required this.game,
    required this.id,
    required this.selected,
    required this.onTap,
  });

  final _Odd game;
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
        scale: selected ? 1.05 : 1,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 150,
          padding: const EdgeInsets.all(12),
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
                  PlayerAvatar(id: id, name: game.nameOf(id), size: 52),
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
              Text(game.nameOf(id),
                  overflow: TextOverflow.ellipsis,
                  style: Brand.display(theme.textTheme.titleMedium, 600)),
              const SizedBox(height: 4),
              Text('“${game.clues[id] ?? '…'}”',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              if (selected) ...[
                const SizedBox(height: 6),
                Text('Your vote',
                    style: Brand.display(theme.textTheme.labelLarge, 700)
                        ?.copyWith(color: color)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Last chance
// ---------------------------------------------------------------------------

class _GuessPage extends StatefulWidget {
  const _GuessPage(this.game);

  final _Odd game;

  @override
  State<_GuessPage> createState() => _GuessPageState();
}

class _GuessPageState extends State<_GuessPage> {
  final _guess = TextEditingController();

  @override
  void dispose() {
    _guess.dispose();
    super.dispose();
  }

  void _send() {
    final text = _guess.text.trim();
    if (text.isEmpty) return;
    widget.game.send({'type': 'guessWord', 'text': text});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    final caught = game.outsider ?? '';
    final isMe = caught == game.me;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayOnce(sound: isMe ? Sound.wrong : Sound.correct, buzz: isMe),
        _RoundHeader(game: game, total: game.seconds('guessSeconds', 25)),
        const SizedBox(height: 24),
        PopIn(
          child: Column(
            children: [
              PlayerAvatar(id: caught, name: game.nameOf(caught), size: 84),
              const SizedBox(height: 10),
              Text(
                isMe
                    ? 'You\'ve been caught!'
                    : '${game.nameOf(caught)} was caught!',
                textAlign: TextAlign.center,
                style: Brand.display(theme.textTheme.headlineMedium, 700),
              ),
              const SizedBox(height: 6),
              Text(
                isMe
                    ? 'Last chance: guess the word to steal '
                        '${OddOneOutGame.stealPoints} points.'
                    : 'They get one guess at the word to steal points…',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (isMe)
          TimerRing(
            endsAt: game.endsAt,
            total: game.seconds('guessSeconds', 25),
            radius: 22,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _guess,
                      autofocus: true,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'A ${game.category.toLowerCase()} word…',
                        prefixIcon: const Icon(Icons.lightbulb_outline),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _send,
                    iconSize: 26,
                    icon: const Icon(Icons.send_rounded),
                    tooltip: 'Guess',
                  ),
                ],
              ),
            ),
          )
        else
          _SecretCard(game: game, compact: true),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Reveal
// ---------------------------------------------------------------------------

class _RevealPage extends StatelessWidget {
  const _RevealPage(this.game);

  final _Odd game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final odd = game.outsider ?? '';
    final iAmOdd = odd == game.me;
    final (emoji, headline, sound) = switch (game.result) {
      'caught' => ('🎉', 'Caught!', iAmOdd ? Sound.wrong : Sound.correct),
      'stolen' => (
          '😈',
          'Caught… but they guessed the word!',
          iAmOdd ? Sound.correct : Sound.wrong,
        ),
      'escaped' => (
          '🕶️',
          'They got away with it!',
          iAmOdd ? Sound.correct : Sound.wrong,
        ),
      _ => ('🚪', 'The Odd One Out left the game', Sound.pop),
    };

    // Votes received, for the tally.
    final received = <String, List<String>>{};
    game.votes.forEach((voter, target) {
      received.putIfAbsent(target, () => []).add(voter);
    });
    final gains = game.gains;
    final after = game.scores;
    final before = {
      for (final e in after.entries) e.key: e.value - (gains[e.key] ?? 0),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayOnce(sound: sound, buzz: (gains[game.me] ?? 0) > 0),
        Text('Round ${game.round + 1} of ${game.rounds}',
            textAlign: TextAlign.center, style: theme.textTheme.labelLarge),
        const SizedBox(height: 10),
        Text('The Odd One Out was…',
            textAlign: TextAlign.center,
            style: Brand.display(theme.textTheme.titleLarge, 500)),
        const SizedBox(height: 10),
        PopIn(
          delay: const Duration(milliseconds: 600),
          child: Column(
            children: [
              PlayerAvatar(id: odd, name: game.nameOf(odd), size: 88),
              const SizedBox(height: 8),
              Text(iAmOdd ? 'You!' : game.nameOf(odd),
                  style: Brand.display(theme.textTheme.displaySmall, 700)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        PopIn(
          delay: const Duration(milliseconds: 1100),
          child: Column(
            children: [
              Text('$emoji $headline',
                  textAlign: TextAlign.center,
                  style: Brand.display(theme.textTheme.headlineSmall, 700)
                      ?.copyWith(color: theme.colorScheme.primary)),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'The word was '),
                  TextSpan(
                    text: game.word ?? '?',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextSpan(text: ' (${game.category})'),
                  if (game.outsiderGuess != null)
                    TextSpan(text: '. They guessed “${game.outsiderGuess}”.'),
                ]),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final id in game.roundPlayers)
                  ListTile(
                    dense: true,
                    leading: PlayerAvatar(id: id, name: game.nameOf(id)),
                    title: Text(
                      (id == game.me ? 'You' : game.nameOf(id)) +
                          (id == odd ? '  🕵️' : ''),
                      style: theme.textTheme.titleSmall,
                    ),
                    subtitle: Text('Clue: “${game.clues[id] ?? '…'}”'),
                    trailing: Wrap(
                      spacing: -6,
                      children: [
                        for (final voter in received[id] ?? const <String>[])
                          PlayerAvatar(
                              id: voter, name: game.nameOf(voter), size: 22),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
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
              game.round + 1 >= game.rounds ? 'See the winners' : 'Next round',
          endsAt: game.endsAt,
          onPressed: () => game.send({'type': 'next', 'round': game.round}),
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

  final _Odd game;

  @override
  Widget build(BuildContext context) {
    final history = game.history;
    final awards = <Award>[];

    String? best(Map<String, int> counts) => counts.isEmpty
        ? null
        : counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;

    final escapes = <String, int>{};
    for (final h in history) {
      final odd = h['outsider'] as String?;
      if (odd != null &&
          (h['result'] == 'escaped' || h['result'] == 'stolen')) {
        escapes[odd] = (escapes[odd] ?? 0) + 1;
      }
    }
    final disguise = best(escapes);
    if (disguise != null) {
      final n = escapes[disguise]!;
      awards.add(Award(
        emoji: '🎭',
        title: 'Master of disguise',
        playerId: disguise,
        detail: 'Fooled everyone $n ${n == 1 ? 'time' : 'times'}',
      ));
    }
    final sleuth = <String, int>{};
    for (final h in history) {
      final odd = h['outsider'];
      ((h['votes'] as Map?) ?? const {}).forEach((voter, target) {
        if (target == odd) sleuth[voter as String] = (sleuth[voter] ?? 0) + 1;
      });
    }
    final detective = best(sleuth);
    if (detective != null) {
      final n = sleuth[detective]!;
      awards.add(Award(
        emoji: '🔍',
        title: 'Super sleuth',
        playerId: detective,
        detail: 'Spotted the faker $n ${n == 1 ? 'time' : 'times'}',
      ));
    }

    return ResultsBoard(
      order: game.playerIds,
      scores: game.scores,
      me: game.me,
      nameOf: game.nameOf,
      awards: awards,
      subtitleOf: (id) {
        final caught = sleuth[id] ?? 0;
        final fooled = escapes[id] ?? 0;
        return '$caught correct ${caught == 1 ? 'vote' : 'votes'} · '
            'escaped $fooled ${fooled == 1 ? 'time' : 'times'}';
      },
      onPlayAgain: () => game.send({
        'type': 'start',
        'rounds': game.rounds,
        if (game.chosen.isNotEmpty) 'categories': game.chosen,
      }),
    );
  }
}
