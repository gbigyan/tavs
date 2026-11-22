import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../net/game_client.dart';
import '../widgets/confetti.dart';
import '../widgets/player_avatar.dart';
import 'group_lobby.dart';
import 'kick.dart';

/// Sketch It for 2–8 players: lobby → drawing → reveal → … → podium.
///
/// The drawer keeps its own copy of the drawing so the pen feels instant,
/// and sends points in small batches. Everyone else's copy is built from
/// the batches the host relays.
class SketchView extends StatelessWidget {
  const SketchView({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final game = _Sketch(client);
    final late =
        client.isHost && (game.phase == 'drawing' || game.phase == 'reveal')
            ? game.lateJoiners
            : const <String>[];
    final page = _page(game);
    if (late.isEmpty) return page;
    return Column(
      children: [
        _LateJoinBanner(
          game: game,
          names: [for (final id in late) game.nameOf(id, you: false)],
        ),
        Expanded(child: page),
      ],
    );
  }

  Widget _page(_Sketch game) {
    final key = ValueKey('${game.phase}-${game.round}-${game.isDrawer}');

    // Drawing pages fill the screen and must not scroll, or the pen would
    // drag the page instead of drawing.
    if (game.phase == 'drawing') {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Stack(
              children: [
                Positioned.fill(
                  child: game.isDrawer
                      ? _DrawerPage(key: key, game: game)
                      : _GuesserPage(key: key, game: game),
                ),
                Positioned.fill(child: _TurnIntro(key: key, game: game)),
              ],
            ),
          ),
        ),
      );
    }

    final Widget page = switch (game.phase) {
      'reveal' => _RevealPage(game),
      'done' => _ResultsPage(game),
      _ => _Lobby(game),
    };
    final celebrate =
        (game.phase == 'reveal' && game.winner != null) || game.phase == 'done';
    return Stack(
      children: [
        Positioned.fill(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: KeyedSubtree(key: key, child: page),
              ),
            ),
          ),
        ),
        if (celebrate)
          Positioned.fill(
            child: ConfettiBurst(
              key: ValueKey('confetti-$key'),
              count: game.phase == 'done' ? 160 : 90,
            ),
          ),
      ],
    );
  }
}

/// Typed reads over the raw state map.
class _Sketch {
  _Sketch(this.client);

  final GameClient client;

  Map<String, Object?> get state => client.state;
  String get phase => state['phase'] as String? ?? 'lobby';
  int get round => state['round'] as int? ?? 0;
  int get turnSeconds => state['turnSeconds'] as int? ?? 90;
  int get turnsEach =>
      state['turnsEach'] as int? ?? SketchGame.defaultTurnsEach;

  /// "Turn 4 of 15".
  (int, int) get progress => SketchGame.turnProgress(state);

  String get me => client.playerId ?? '';
  String get drawer => state['drawer'] as String? ?? '';
  bool get isDrawer => drawer.isNotEmpty && drawer == me;
  String? get word => state['word'] as String?;
  String? get result => state['result'] as String?;
  String? get winner => state['winner'] as String?;
  int get points => state['points'] as int? ?? 0;
  int get drawerPoints => state['drawerPoints'] as int? ?? 0;

  List<String> get playerIds =>
      ((state['players'] as List?) ?? const []).cast<String>();

  /// Everyone playing, in join order.
  List<PlayerInfo> get players => [
        for (final id in playerIds)
          client.players.firstWhere(
            (p) => p.id == id,
            orElse: () => PlayerInfo(id: id, name: '?', connected: false),
          ),
      ];

  List<PlayerInfo> get guessers =>
      players.where((p) => p.id != drawer).toList();

  Map<String, int> get scores => {
        for (final e in ((state['scores'] as Map?) ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      };

  List<Object?> get strokes => (state['strokes'] as List?) ?? const [];

  /// Typed guesses, oldest first: (who, what).
  List<(String, String)> get guesses => [
        for (final g in (state['guesses'] as List? ?? const []))
          if (g is Map) (g['by'] as String? ?? '', g['text'] as String? ?? ''),
      ];

  String nameOf(String id, {bool you = true}) {
    if (you && id == me) return 'You';
    for (final p in client.players) {
      if (p.id == id) return p.name;
    }
    return '?';
  }

  /// Players who joined mid-game, until the host restarts or carries on.
  List<String> get lateJoiners => [
        for (final id in (state['lateJoiners'] as List? ?? const []))
          if (playerIds.contains(id)) id as String,
      ];

  /// Who draws after this turn, or null when the game is over.
  String? get nextDrawer => SketchGame.nextDrawer(state);

  void send(Map<String, Object?> action) => client.sendAction(action);
}

// ---------------------------------------------------------------------------
// Lobby
// ---------------------------------------------------------------------------

class _Lobby extends StatefulWidget {
  const _Lobby(this.game);

  final _Sketch game;

  @override
  State<_Lobby> createState() => _LobbyState();
}

class _LobbyState extends State<_Lobby> {
  late int _turnsEach = widget.game.turnsEach;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final theme = Theme.of(context);
    final count = max(2, game.playerIds.length);
    final minutes = (count * _turnsEach * game.turnSeconds / 60).ceil();

    return GroupLobby(
      client: game.client,
      title: 'Sketch It',
      description: 'Take turns drawing a secret word while everyone else '
          'races to guess it. The faster the guess, the more points.',
      maxPlayers: const SketchGame().maxPlayers,
      onStart: () => game.send({'type': 'start', 'turnsEach': _turnsEach}),
      settings: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Turns to draw, each', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              for (final n in SketchGame.turnsEachOptions)
                ButtonSegment(value: n, label: Text('$n')),
            ],
            selected: {_turnsEach},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _turnsEach = s.first),
          ),
          const SizedBox(height: 6),
          Text(
            'With $count players: ${count * _turnsEach} drawings, '
            'up to about $minutes minutes.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Drawing: the drawer's side
// ---------------------------------------------------------------------------

class _DrawerPage extends StatefulWidget {
  const _DrawerPage({super.key, required this.game});

  final _Sketch game;

  @override
  State<_DrawerPage> createState() => _DrawerPageState();
}

class _DrawerPageState extends State<_DrawerPage> {
  /// This device's copy of the drawing, ahead of the host by up to one batch.
  late Map<String, Object?> _local = {'strokes': widget.game.strokes};

  /// Segments drawn but not yet sent.
  final List<Map<String, Object?>> _pending = [];
  late final Timer _flusher;
  bool _wasInRoom = true;

  int _color = 0;
  int _width = 1;
  int _activeStroke = -1;
  Offset? _lastPoint;

  /// Points closer than this (in canvas units) to the last one are skipped.
  static const _minStep = 3.0;

  /// Batches go out ten times a second, well under the host's rate limit.
  static const _flushEvery = Duration(milliseconds: 100);

  @override
  void initState() {
    super.initState();
    _flusher = Timer.periodic(_flushEvery, (_) => _flush());
  }

  @override
  void didUpdateWidget(_DrawerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final inRoom = widget.game.client.inRoom;
    if (inRoom && !_wasInRoom) {
      // Back after a dropped connection. Batches may have been lost on the
      // way, so start again from what the host has.
      _pending.clear();
      _local = {'strokes': widget.game.strokes};
    }
    _wasInRoom = inRoom;
  }

  @override
  void dispose() {
    _flusher.cancel();
    _flush();
    super.dispose();
  }

  List<Object?> get _strokes => _local['strokes'] as List<Object?>;

  void _flush() {
    if (_pending.isEmpty || !widget.game.client.inRoom) return;
    widget.game.send({'type': 'draw', 's': List.of(_pending)});
    _pending.clear();
  }

  void _add(Map<String, Object?> segment) {
    final next = SketchGame.addSegments(_local, [segment]);
    if (identical(next, _local)) return; // Over the size limit.
    setState(() => _local = next);
    final last = _pending.isEmpty ? null : _pending.last;
    if (last != null && last['i'] == segment['i']) {
      last['p'] = [...(last['p'] as List), ...(segment['p'] as List)];
    } else {
      _pending.add(Map.of(segment));
    }
  }

  void _penDown(Offset p) {
    _activeStroke = _strokes.length;
    _lastPoint = p;
    _add({
      'i': _activeStroke,
      'c': _color,
      'w': _width,
      'p': [p.dx.round(), p.dy.round()],
    });
  }

  void _penMove(Offset p) {
    final last = _lastPoint;
    if (_activeStroke < 0 || last == null) return;
    if ((p - last).distance < _minStep) return;
    _lastPoint = p;
    _add({
      'i': _activeStroke,
      'p': [p.dx.round(), p.dy.round()],
    });
  }

  void _penUp() {
    _activeStroke = -1;
    _lastPoint = null;
  }

  /// Sends what is drawn so far, then [action], so the host sees them in
  /// the order they happened.
  void _sendAfterDrawing(Map<String, Object?> action) {
    _flush();
    widget.game.send(action);
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    _sendAfterDrawing({'type': 'undo'});
    setState(
        () => _local = {'strokes': _strokes.sublist(0, _strokes.length - 1)});
  }

  void _clear() {
    _sendAfterDrawing({'type': 'clear'});
    setState(() => _local = {'strokes': <Object?>[]});
  }

  /// Ends the turn: [by] guessed it first.
  void _markCorrect(String by) =>
      _sendAfterDrawing({'type': 'correct', 'by': by});

  Future<void> _pickWinner() async {
    final game = widget.game;
    final guessers = game.guessers;
    if (guessers.length == 1) {
      _markCorrect(guessers.single.id);
      return;
    }
    // Most recent guess by each player, to jog the drawer's memory.
    final latest = <String, String>{
      for (final (by, text) in game.guesses) by: text,
    };
    final by = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Who guessed it first?',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              for (final p in guessers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    tileColor:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    leading: PlayerAvatar(id: p.id, name: p.name),
                    title: Text(p.name),
                    subtitle:
                        latest[p.id] == null ? null : Text('“${latest[p.id]}”'),
                    trailing: const Icon(Icons.check_circle_outline),
                    onTap: () => Navigator.pop(context, p.id),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (by != null && mounted) _markCorrect(by);
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final theme = Theme.of(context);
    final empty = _strokes.isEmpty;
    final guessers = game.guessers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TurnHeader(game: game),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Draw: '),
                  TextSpan(
                    text: game.word ?? '…',
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(color: theme.colorScheme.primary),
                  ),
                ]),
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (empty)
              TextButton.icon(
                onPressed: () => game.send({'type': 'skip'}),
                icon: const Icon(Icons.shuffle, size: 18),
                label: const Text('New word'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: Center(
            child: SketchCanvas(
              strokes: _strokes,
              onPenDown: _penDown,
              onPenMove: _penMove,
              onPenUp: _penUp,
            ),
          ),
        ),
        const SizedBox(height: 6),
        _Toolbar(
          color: _color,
          width: _width,
          onColor: (c) => setState(() => _color = c),
          onWidth: (w) => setState(() => _width = w),
          onUndo: empty ? null : _undo,
          onClear: empty ? null : _clear,
        ),
        const SizedBox(height: 6),
        _GuessStrip(game: game, emptyText: 'Typed guesses show up here'),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: guessers.isEmpty ? null : _pickWinner,
          icon: const Icon(Icons.emoji_events_outlined),
          label: Text(guessers.length == 1
              ? '${guessers.single.name} got it!'
              : 'Someone got it!'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        ),
      ],
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.color,
    required this.width,
    required this.onColor,
    required this.onWidth,
    required this.onUndo,
    required this.onClear,
  });

  final int color;
  final int width;
  final ValueChanged<int> onColor;
  final ValueChanged<int> onWidth;
  final VoidCallback? onUndo;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget dot({
      required bool selected,
      required double size,
      required Color fill,
      required VoidCallback onTap,
      required String label,
    }) {
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 20,
          child: Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color:
                    selected ? theme.colorScheme.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
            ),
          ),
        ),
      );
    }

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < SketchGame.eraserColor; i++)
              dot(
                selected: color == i,
                size: 22,
                fill: sketchColors[i],
                onTap: () => onColor(i),
                label: 'Colour ${i + 1}',
              ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < sketchWidths.length; i++)
              dot(
                selected: width == i,
                size: 6.0 + i * 7,
                fill: theme.colorScheme.onSurface,
                onTap: () => onWidth(i),
                label: ['Thin', 'Medium', 'Thick'][i],
              ),
            _EraserButton(
              selected: color == SketchGame.eraserColor,
              onTap: () => onColor(SketchGame.eraserColor),
            ),
            IconButton(
              onPressed: onUndo,
              icon: const Icon(Icons.undo),
              tooltip: 'Undo',
            ),
            IconButton(
              onPressed: onClear,
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Clear',
            ),
          ],
        ),
      ],
    );
  }
}

/// The eraser tool: a little two-tone eraser block, outlined when on.
class _EraserButton extends StatelessWidget {
  const _EraserButton({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: 'Eraser',
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Eraser',
        child: InkResponse(
          onTap: onTap,
          radius: 22,
          child: Container(
            width: 40,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              border: Border.all(
                color:
                    selected ? theme.colorScheme.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
            child: Transform.rotate(
              angle: -0.6,
              child: Container(
                width: 24,
                height: 12,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                      color: theme.colorScheme.onSurface, width: 1.2),
                ),
                child: Row(
                  children: [
                    Expanded(child: Container(color: const Color(0xFFF48FB1))),
                    Expanded(child: Container(color: Colors.white)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Drawing: the guessers' side
// ---------------------------------------------------------------------------

class _GuesserPage extends StatefulWidget {
  const _GuesserPage({super.key, required this.game});

  final _Sketch game;

  @override
  State<_GuesserPage> createState() => _GuesserPageState();
}

class _GuesserPageState extends State<_GuesserPage> {
  final _guess = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _guess.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _guess.text.trim();
    if (text.isEmpty) return;
    widget.game.send({'type': 'guess', 'text': text});
    _guess.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final theme = Theme.of(context);
    final drawer = game.nameOf(game.drawer);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TurnHeader(game: game),
        const SizedBox(height: 6),
        Text('$drawer is drawing. What is it?',
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 6),
        Expanded(
          child: Center(child: SketchCanvas(strokes: game.strokes)),
        ),
        const SizedBox(height: 6),
        _GuessStrip(
          game: game,
          emptyText: 'Shout it out on your call, or type it below',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _guess,
                focusNode: _focus,
                maxLength: SketchGame.maxGuessLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Your guess',
                  border: OutlineInputBorder(),
                  counterText: '',
                  isDense: true,
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _send,
              icon: const Icon(Icons.send),
              tooltip: 'Send guess',
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Type the word to score at once, or say it and $drawer marks '
          'you. Faster guesses score more.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// The latest typed guesses, newest first, each with its guesser's colour.
class _GuessStrip extends StatelessWidget {
  const _GuessStrip({required this.game, required this.emptyText});

  final _Sketch game;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guesses = game.guesses;
    return SizedBox(
      height: 36,
      child: guesses.isEmpty
          ? Center(
              child: Text(emptyText,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            )
          : ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final (i, (by, text)) in guesses.reversed.indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _PopIn(
                      // Only the newest guess pops; the rest just slide over.
                      key: ValueKey('g${guesses.length - i}'),
                      child: Chip(
                        avatar: PlayerAvatar(
                            id: by,
                            name: game.nameOf(by, you: false),
                            size: 22),
                        label: Text(text),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Turn count, the countdown, and everyone's score at a glance.
class _TurnHeader extends StatelessWidget {
  const _TurnHeader({required this.game});

  final _Sketch game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (played, total) = game.progress;
    final scores = game.scores;
    final offline = game.players.where((p) => !p.connected).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Turn $played of $total', style: theme.textTheme.labelLarge),
            const Spacer(),
            _Countdown(
              endsAt: game.client.timerEndsAt,
              total: Duration(seconds: game.turnSeconds),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final p in game.players)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _HostMenu(
                    game: game,
                    player: p,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
                      decoration: BoxDecoration(
                        color: p.id == game.drawer
                            ? playerColor(p.id).withValues(alpha: 0.18)
                            : theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(20),
                        border: p.id == game.drawer
                            ? Border.all(color: playerColor(p.id), width: 1.5)
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PlayerAvatar(
                            id: p.id,
                            name: p.name,
                            size: 26,
                            dimmed: !p.connected,
                          ),
                          const SizedBox(width: 6),
                          if (p.id == game.drawer) ...[
                            const Icon(Icons.brush, size: 14),
                            const SizedBox(width: 3),
                          ],
                          Text(
                            '${scores[p.id] ?? 0}',
                            style: theme.textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (offline.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${offline.map((p) => p.name).join(', ')} lost connection…',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}

/// For the host, a menu on another player's chip with "Remove". Everyone
/// else just sees the chip.
class _HostMenu extends StatelessWidget {
  const _HostMenu({
    required this.game,
    required this.player,
    required this.child,
  });

  final _Sketch game;
  final PlayerInfo player;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final client = game.client;
    if (!client.isHost || player.id == client.playerId) return child;
    // The dialog opens from this widget's context, which outlives the menu.
    return PopupMenuButton<String>(
      tooltip: '${player.name}: options',
      position: PopupMenuPosition.under,
      onSelected: (_) => confirmKick(context, client, player),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'remove',
          child: ListTile(
            leading: const Icon(Icons.person_remove_outlined),
            title: Text('Remove ${player.name}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
      child: child,
    );
  }
}

/// Shown to the host when someone joins mid-game: restart so everyone
/// starts even, or carry on (the newcomer still gets their turns).
class _LateJoinBanner extends StatelessWidget {
  const _LateJoinBanner({required this.game, required this.names});

  final _Sketch game;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final who = names.length == 1
        ? '${names.single} joined'
        : '${names.sublist(0, names.length - 1).join(', ')} and '
            '${names.last} joined';
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.person_add_alt_1,
                      color: theme.colorScheme.onSecondaryContainer),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                        '$who mid-game. Restart so everyone starts even?',
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSecondaryContainer)),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => game.send({'type': 'keepPlaying'}),
                    child: const Text('Keep playing'),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: () => game.send({'type': 'restart'}),
                    child: const Text('Restart'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The turn timer. In the last ten seconds it turns red and every tick
/// gives it a little punch.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.endsAt, required this.total});

  final DateTime? endsAt;
  final Duration total;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
        const Duration(milliseconds: 250), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final endsAt = widget.endsAt;
    final left =
        endsAt == null ? widget.total : endsAt.difference(DateTime.now());
    final seconds = max(0, (left.inMilliseconds / 1000).ceil());
    final urgent = seconds <= 10;
    final color =
        urgent ? theme.colorScheme.error : theme.colorScheme.onSurface;
    final fraction = widget.total.inMilliseconds == 0
        ? 0.0
        : (left.inMilliseconds / widget.total.inMilliseconds).clamp(0.0, 1.0);

    final clock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(
            value: fraction,
            strokeWidth: 3,
            color: color,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
          style: theme.textTheme.titleMedium?.copyWith(
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
    if (!urgent || seconds == 0) return clock;

    // A fresh animation every second: pop big, settle back, with a shake.
    return TweenAnimationBuilder<double>(
      key: ValueKey(seconds),
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
      builder: (context, v, child) => Transform.translate(
        offset: Offset(sin(v * pi * 6) * 3 * v, 0),
        child: Transform.scale(scale: 1 + 0.35 * v, child: child),
      ),
      child: clock,
    );
  }
}

/// "Ben is drawing!" card that bounces in at the start of each turn and
/// gets out of the way after a moment.
class _TurnIntro extends StatefulWidget {
  const _TurnIntro({super.key, required this.game});

  final _Sketch game;

  @override
  State<_TurnIntro> createState() => _TurnIntroState();
}

class _TurnIntroState extends State<_TurnIntro>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final theme = Theme.of(context);
    final mine = game.isDrawer;
    final color = playerColor(game.drawer);
    final scaleIn = CurvedAnimation(
        parent: _c, curve: const Interval(0, 0.3, curve: Curves.elasticOut));
    final fadeOut = CurvedAnimation(
        parent: _c, curve: const Interval(0.75, 1, curve: Curves.easeIn));

    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        if (_c.isCompleted) return const SizedBox.shrink();
        final opacity = 1 - fadeOut.value;
        return IgnorePointer(
          child: Container(
            color: theme.colorScheme.surface.withValues(alpha: 0.7 * opacity),
            alignment: Alignment.center,
            child: Opacity(
              opacity: opacity,
              child: Transform.scale(
                scale: 0.4 + 0.6 * scaleIn.value,
                child: Transform.rotate(
                  angle: (1 - scaleIn.value) * -0.2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 28, vertical: 22),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.5),
                          blurRadius: 30,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(mine ? '✏️' : '👀',
                            style: const TextStyle(fontSize: 44)),
                        const SizedBox(height: 4),
                        Text(
                          mine
                              ? 'Your turn to draw!'
                              : '${game.nameOf(game.drawer)} is drawing!',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall?.copyWith(
                              color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          mine
                              ? 'Keep the word secret'
                              : 'Guess fast for more points',
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Scales a child in with a little bounce the first time it is built.
class _PopIn extends StatelessWidget {
  const _PopIn({super.key, required this.child, this.delay = Duration.zero});

  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final total = delay + const Duration(milliseconds: 550);
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      builder: (context, t, child) {
        final v = Curves.elasticOut
            .transform(((t - start) / (1 - start)).clamp(0.0, 1.0));
        return Opacity(
          opacity: t < start ? 0 : 1,
          child: Transform.scale(scale: v, child: child),
        );
      },
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// Reveal
// ---------------------------------------------------------------------------

class _RevealPage extends StatelessWidget {
  const _RevealPage(this.game);

  final _Sketch game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final winner = game.winner;
    final drawer = game.drawer;
    final next = game.nextDrawer;

    final String emoji;
    final String headline;
    switch (game.result) {
      case 'correct':
        emoji = '🎉';
        headline = winner == game.me
            ? 'You got it!'
            : '${game.nameOf(winner ?? '')} got it!';
      case 'skipped':
        emoji = '🚪';
        headline = '${game.nameOf(drawer, you: false)} left. Turn skipped';
      default:
        emoji = '⏰';
        headline = 'Time\'s up!';
    }

    // Points from this turn, to animate the leaderboard from before to after.
    final gained = <String, int>{
      if (winner != null) winner: game.points,
      if (winner != null && drawer.isNotEmpty) drawer: game.drawerPoints,
    };
    final after = game.scores;
    final before = {
      for (final e in after.entries) e.key: e.value - (gained[e.key] ?? 0),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Turn ${game.progress.$1} of ${game.progress.$2}',
            textAlign: TextAlign.center, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        _PopIn(
          child: Column(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 56)),
              Text(
                headline,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: winner != null ? theme.colorScheme.primary : null,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'The word was '),
            TextSpan(
              text: game.word ?? '?',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ]),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        if (winner != null) ...[
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _PopIn(
                delay: const Duration(milliseconds: 250),
                child: _PointsBadge(
                  id: winner,
                  label: '${game.nameOf(winner)} +${game.points}',
                ),
              ),
              if (drawer.isNotEmpty)
                _PopIn(
                  delay: const Duration(milliseconds: 450),
                  child: _PointsBadge(
                    id: drawer,
                    label: '${game.nameOf(drawer)} +${game.drawerPoints} '
                        'for drawing',
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: SketchCanvas(strokes: game.strokes),
          ),
        ),
        const SizedBox(height: 14),
        _Leaderboard(game: game, before: before, after: after),
        const SizedBox(height: 16),
        _NextButton(game: game, next: next),
      ],
    );
  }
}

class _PointsBadge extends StatelessWidget {
  const _PointsBadge({required this.id, required this.label});

  final String id;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = playerColor(id);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 12),
        ],
      ),
      child: Text(label,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
    );
  }
}

/// "Next: Ben draws" with a countdown to when it happens by itself.
class _NextButton extends StatefulWidget {
  const _NextButton({required this.game, required this.next});

  final _Sketch game;
  final String? next;

  @override
  State<_NextButton> createState() => _NextButtonState();
}

class _NextButtonState extends State<_NextButton> {
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
        const Duration(milliseconds: 250), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final next = widget.next;
    final endsAt = game.client.timerEndsAt;
    final left = endsAt == null
        ? null
        : max(0,
            (endsAt.difference(DateTime.now()).inMilliseconds / 1000).ceil());
    final label = next == null
        ? 'See the winners'
        : next == game.me
            ? 'Next: your turn to draw'
            : 'Next: ${game.nameOf(next)} draws';
    return FilledButton(
      onPressed: () => game.send({'type': 'next', 'round': game.round}),
      style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
      child: Text(left == null ? label : '$label  ($left)'),
    );
  }
}

/// Everyone's score, ranked. On first build it shows the scores from
/// before this turn, then slides rows into their new places while the
/// numbers count up.
class _Leaderboard extends StatefulWidget {
  const _Leaderboard({
    required this.game,
    required this.before,
    required this.after,
  });

  final _Sketch game;
  final Map<String, int> before;
  final Map<String, int> after;

  @override
  State<_Leaderboard> createState() => _LeaderboardState();
}

class _LeaderboardState extends State<_Leaderboard> {
  bool _showAfter = false;
  Timer? _delay;

  static const _rowHeight = 52.0;

  @override
  void initState() {
    super.initState();
    final changed =
        widget.before.entries.any((e) => widget.after[e.key] != e.value);
    if (changed) {
      _delay = Timer(const Duration(milliseconds: 900),
          () => mounted ? setState(() => _showAfter = true) : null);
    } else {
      _showAfter = true;
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  List<String> _ranked(Map<String, int> scores, List<String> order) {
    final ids = [...order];
    ids.sort((a, b) {
      final diff = (scores[b] ?? 0) - (scores[a] ?? 0);
      return diff != 0 ? diff : order.indexOf(a) - order.indexOf(b);
    });
    return ids;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    final order = game.playerIds;
    final scores = _showAfter ? widget.after : widget.before;
    final ranked = _ranked(scores, order);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: _rowHeight * order.length,
        child: Stack(
          children: [
            for (final id in order)
              AnimatedPositioned(
                key: ValueKey(id),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutBack,
                top: _rowHeight * ranked.indexOf(id),
                left: 0,
                right: 0,
                height: _rowHeight,
                child: _LeaderRow(
                  // Equal scores share a place.
                  rank: 1 +
                      order
                          .where((o) => (scores[o] ?? 0) > (scores[id] ?? 0))
                          .length,
                  id: id,
                  name: game.nameOf(id, you: false),
                  isMe: id == game.me,
                  from: widget.before[id] ?? 0,
                  to: scores[id] ?? 0,
                  gain: _showAfter
                      ? (widget.after[id] ?? 0) - (widget.before[id] ?? 0)
                      : 0,
                  theme: theme,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LeaderRow extends StatelessWidget {
  const _LeaderRow({
    required this.rank,
    required this.id,
    required this.name,
    required this.isMe,
    required this.from,
    required this.to,
    required this.gain,
    required this.theme,
  });

  final int rank;
  final String id;
  final String name;
  final bool isMe;
  final int from;
  final int to;
  final int gain;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      color: isMe ? theme.colorScheme.primary.withValues(alpha: 0.08) : null,
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text(rank == 1 ? '👑' : '$rank',
                style: theme.textTheme.titleMedium),
          ),
          PlayerAvatar(id: id, name: name, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Text(isMe ? '$name (you)' : name,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium),
          ),
          AnimatedOpacity(
            opacity: gain > 0 ? 1 : 0,
            duration: const Duration(milliseconds: 300),
            child: Text('+$gain  ',
                style: theme.textTheme.labelLarge?.copyWith(
                    color: playerColor(id), fontWeight: FontWeight.w800)),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: from.toDouble(), end: to.toDouble()),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOut,
            builder: (context, v, _) => Text(
              '${v.round()}',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Results: the podium
// ---------------------------------------------------------------------------

class _ResultsPage extends StatelessWidget {
  const _ResultsPage(this.game);

  final _Sketch game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scores = game.scores;
    final order = game.playerIds;
    final ranked = [...order]..sort((a, b) {
        final diff = (scores[b] ?? 0) - (scores[a] ?? 0);
        return diff != 0 ? diff : order.indexOf(a) - order.indexOf(b);
      });
    // Shared places: equal scores share a rank.
    int rankOf(String id) =>
        1 + ranked.where((o) => (scores[o] ?? 0) > (scores[id] ?? 0)).length;
    final top = (scores[ranked.firstOrNull] ?? 0);
    final winners = ranked.where((id) => (scores[id] ?? 0) == top).toList();
    final headline = winners.length > 1
        ? 'It\'s a tie!'
        : winners.single == game.me
            ? 'You win!'
            : '${game.nameOf(winners.single, you: false)} wins!';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PopIn(
          child: Text(headline,
              textAlign: TextAlign.center,
              style: theme.textTheme.displaySmall
                  ?.copyWith(color: theme.colorScheme.primary)),
        ),
        const SizedBox(height: 20),
        _Podium(game: game, ranked: ranked.take(3).toList(), rankOf: rankOf),
        const SizedBox(height: 20),
        Card(
          child: Column(
            children: [
              for (final (i, id) in ranked.indexed)
                _PopIn(
                  delay: Duration(milliseconds: 1600 + 120 * i),
                  child: ListTile(
                    leading: SizedBox(
                      width: 64,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 24,
                            child: Text('${rankOf(id)}',
                                style: theme.textTheme.titleMedium),
                          ),
                          PlayerAvatar(
                              id: id, name: game.nameOf(id, you: false)),
                        ],
                      ),
                    ),
                    title: Text(game.nameOf(id, you: false) +
                        (id == game.me ? ' (you)' : '')),
                    subtitle: Text(_bestTurn(id)),
                    trailing: Text('${scores[id] ?? 0}',
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: () =>
              game.send({'type': 'start', 'turnsEach': game.turnsEach}),
          icon: const Icon(Icons.replay),
          label: const Text('Play again'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        ),
      ],
    );
  }

  /// A line about the player's game: guesses and drawings that landed.
  String _bestTurn(String id) {
    final history = [
      for (final h in (game.state['history'] as List? ?? const []))
        if (h is Map) h,
    ];
    final guessed = history.where((h) => h['winner'] == id).length;
    final drawn =
        history.where((h) => h['drawer'] == id && h['winner'] != null).length;
    return '$guessed guessed · $drawn of their drawings guessed';
  }
}

/// The top three on blocks that rise one after another (third, second,
/// then first), with a bouncing crown for the winner.
class _Podium extends StatefulWidget {
  const _Podium(
      {required this.game, required this.ranked, required this.rankOf});

  final _Sketch game;
  final List<String> ranked;
  final int Function(String) rankOf;

  @override
  State<_Podium> createState() => _PodiumState();
}

class _PodiumState extends State<_Podium> with TickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..forward();
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _rise.dispose();
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    final scores = game.scores;
    final ranked = widget.ranked;
    // Display order: second, first, third.
    final slots = <(String, double, Interval)>[
      if (ranked.length > 1)
        (ranked[1], 110, const Interval(0.3, 0.65, curve: Curves.easeOutBack)),
      (ranked[0], 150, const Interval(0.6, 1, curve: Curves.easeOutBack)),
      if (ranked.length > 2)
        (ranked[2], 80, const Interval(0, 0.35, curve: Curves.easeOutBack)),
    ];

    // Tall enough for the winner's crown, avatar, name, score and block.
    return SizedBox(
      height: 310,
      child: AnimatedBuilder(
        animation: Listenable.merge([_rise, _bounce]),
        builder: (context, _) => Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final (id, height, interval) in slots)
              Expanded(
                child: Builder(builder: (context) {
                  final t = interval.transform(_rise.value);
                  final rank = widget.rankOf(id);
                  final first = rank == 1;
                  final color = playerColor(id);
                  return Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (first)
                          Transform.translate(
                            offset: Offset(0, -6 * _bounce.value),
                            child: const Text('👑',
                                style: TextStyle(fontSize: 30)),
                          ),
                        PlayerAvatar(
                          id: id,
                          name: game.nameOf(id, you: false),
                          size: first ? 52 : 42,
                        ),
                        const SizedBox(height: 4),
                        Text(game.nameOf(id, you: false),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall),
                        Text('${scores[id] ?? 0}',
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Container(
                          height: max(0, height * t),
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.topCenter,
                          padding: const EdgeInsets.only(top: 8),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [color, color.withValues(alpha: 0.6)],
                            ),
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(12)),
                          ),
                          child: t > 0.5
                              ? Text('$rank',
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800))
                              : null,
                        ),
                      ],
                    ),
                  );
                }),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Canvas
// ---------------------------------------------------------------------------

/// Pen colours, by the index sent over the wire. Drawn on white in both
/// light and dark mode, so both partners see the same picture.
const sketchColors = [
  Color(0xFF1F1F1F),
  Color(0xFFE53935),
  Color(0xFF1E88E5),
  Color(0xFF43A047),
  Color(0xFFFB8C00),
  Color(0xFF8E24AA),
  // The eraser (SketchGame.eraserColor): the canvas colour.
  Colors.white,
];

/// Pen widths in canvas units (the canvas is 1000 units across).
const sketchWidths = [5.0, 12.0, 28.0];

/// A square drawing surface. Pass the pen callbacks to make it drawable;
/// positions are reported in canvas units, 0 to 1000.
class SketchCanvas extends StatefulWidget {
  const SketchCanvas({
    super.key,
    required this.strokes,
    this.onPenDown,
    this.onPenMove,
    this.onPenUp,
  });

  final List<Object?> strokes;
  final ValueChanged<Offset>? onPenDown;
  final ValueChanged<Offset>? onPenMove;
  final VoidCallback? onPenUp;

  @override
  State<SketchCanvas> createState() => _SketchCanvasState();
}

class _SketchCanvasState extends State<SketchCanvas> {
  /// The finger or mouse that is drawing. Others are ignored.
  int? _pointer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onPenDown = widget.onPenDown;
    final onPenMove = widget.onPenMove;
    final onPenUp = widget.onPenUp;
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = SketchGame.canvasSize / box.maxWidth;
          Offset toCanvas(Offset local) => Offset(
                (local.dx * scale).clamp(0, SketchGame.canvasSize.toDouble()),
                (local.dy * scale).clamp(0, SketchGame.canvasSize.toDouble()),
              );
          Widget surface = DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _SketchPainter(widget.strokes),
                  size: Size.infinite,
                ),
              ),
            ),
          );

          if (onPenDown == null) return surface;
          return MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                if (_pointer != null) return; // One finger draws at a time.
                _pointer = e.pointer;
                onPenDown(toCanvas(e.localPosition));
              },
              onPointerMove: (e) {
                if (e.pointer == _pointer) {
                  onPenMove?.call(toCanvas(e.localPosition));
                }
              },
              onPointerUp: (e) {
                if (e.pointer != _pointer) return;
                _pointer = null;
                onPenUp?.call();
              },
              onPointerCancel: (e) {
                if (e.pointer != _pointer) return;
                _pointer = null;
                onPenUp?.call();
              },
              child: surface,
            ),
          );
        },
      ),
    );
  }
}

class _SketchPainter extends CustomPainter {
  _SketchPainter(this.strokes);

  final List<Object?> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / SketchGame.canvasSize;
    for (final raw in strokes) {
      if (raw is! Map) continue;
      final points = (raw['p'] as List?)?.cast<num>() ?? const <num>[];
      if (points.length < 2) continue;
      final c = raw['c'] as int? ?? 0;
      final w = raw['w'] as int? ?? 1;
      final paint = Paint()
        ..color = sketchColors[c.clamp(0, sketchColors.length - 1)]
        ..strokeWidth =
            sketchWidths[w.clamp(0, sketchWidths.length - 1)] * scale
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (points.length == 2) {
        // A tap leaves a dot.
        canvas.drawCircle(
          Offset(points[0] * scale, points[1] * scale),
          paint.strokeWidth / 2,
          paint..style = PaintingStyle.fill,
        );
        continue;
      }
      final path = Path()..moveTo(points[0] * scale, points[1] * scale);
      for (var i = 2; i + 1 < points.length; i += 2) {
        path.lineTo(points[i] * scale, points[i + 1] * scale);
      }
      canvas.drawPath(path, paint);
    }
  }

  // The drawing is replaced, never changed in place, so a new list means
  // something changed.
  @override
  bool shouldRepaint(_SketchPainter old) => !identical(old.strokes, strokes);
}
