import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../net/game_client.dart';
import 'partner_lobby.dart';

/// Sketch It: lobby → drawing → reveal → … → results.
///
/// The drawer keeps its own copy of the drawing so the pen feels instant,
/// and sends points in small batches. The guesser's copy is built from the
/// batches the host relays.
class SketchView extends StatelessWidget {
  const SketchView({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final game = _Sketch(client);
    final key = ValueKey('${game.phase}-${game.round}-${game.isDrawer}');

    // Drawing pages fill the screen and must not scroll, or the pen would
    // drag the page instead of drawing.
    if (game.phase == 'drawing') {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: game.isDrawer
                ? _DrawerPage(key: key, game: game)
                : _GuesserPage(key: key, game: game),
          ),
        ),
      );
    }

    final Widget page = switch (game.phase) {
      'reveal' => _RevealPage(game),
      'done' => _ResultsPage(game),
      _ => PartnerLobby(
          client: client,
          title: 'Sketch It',
          description: 'Take turns: one of you draws a secret word, the other '
              'guesses. ${game.turnSeconds} seconds per drawing.',
        ),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: KeyedSubtree(key: key, child: page),
        ),
      ),
    );
  }
}

/// Typed reads over the raw state map.
class _Sketch {
  _Sketch(this.client);

  final GameClient client;

  Map<String, Object?> get _s => client.state;
  String get phase => _s['phase'] as String? ?? 'lobby';
  int get round => _s['round'] as int? ?? 0;
  int get rounds => _s['rounds'] as int? ?? 6;
  int get score => _s['score'] as int? ?? 0;
  int get turnSeconds => _s['turnSeconds'] as int? ?? 90;
  bool get isLastRound => round + 1 >= rounds;

  String get me => client.playerId ?? '';
  String get drawer => _s['drawer'] as String? ?? '';
  bool get isDrawer => drawer.isNotEmpty && drawer == me;
  String? get word => _s['word'] as String?;
  String? get result => _s['result'] as String?;

  List<Object?> get strokes => (_s['strokes'] as List?) ?? const [];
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

  /// The player who draws the turn after this one.
  String get nextDrawer {
    final players = ((_s['players'] as List?) ?? const []).cast<String>();
    if (players.isEmpty) return '';
    return players[(round + 1) % players.length];
  }

  void send(Map<String, Object?> action) => client.sendAction(action);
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

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final theme = Theme.of(context);
    final empty = _strokes.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TurnHeader(game: game),
        const SizedBox(height: 8),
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
        const SizedBox(height: 8),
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
        const SizedBox(height: 8),
        _Toolbar(
          color: _color,
          width: _width,
          onColor: (c) => setState(() => _color = c),
          onWidth: (w) => setState(() => _width = w),
          onUndo: empty ? null : _undo,
          onClear: empty ? null : _clear,
        ),
        const SizedBox(height: 8),
        _GuessStrip(
          guesses: game.guesses,
          emptyText: '${game.partnerName}\'s guesses show up here',
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () => _sendAfterDrawing({'type': 'correct'}),
          icon: const Icon(Icons.check),
          label: Text('${game.partnerName} got it!'),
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
            for (var i = 0; i < sketchColors.length; i++)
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

// ---------------------------------------------------------------------------
// Drawing: the guesser's side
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
        const SizedBox(height: 8),
        Text('$drawer is drawing. What is it?',
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Expanded(
          child: Center(child: SketchCanvas(strokes: game.strokes)),
        ),
        const SizedBox(height: 8),
        _GuessStrip(
          guesses: game.guesses,
          emptyText: 'Say it out loud on your call, or type it below',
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
        const SizedBox(height: 6),
        Text(
          '$drawer marks it when you get it right.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// The most recent guesses, newest first.
class _GuessStrip extends StatelessWidget {
  const _GuessStrip({required this.guesses, required this.emptyText});

  final List<String> guesses;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                for (final g in guesses.reversed)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Chip(
                      label: Text(g),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Turn count, score, partner status and the countdown.
class _TurnHeader extends StatelessWidget {
  const _TurnHeader({required this.game});

  final _Sketch game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
            _Countdown(
              endsAt: game.client.timerEndsAt,
              total: Duration(seconds: game.turnSeconds),
            ),
          ],
        ),
        if (partner != null && !partner.connected)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${partner.name} lost connection. Waiting for them…',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error)),
          ),
      ],
    );
  }
}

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

    return Row(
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
  }
}

// ---------------------------------------------------------------------------
// Reveal and results
// ---------------------------------------------------------------------------

class _RevealPage extends StatelessWidget {
  const _RevealPage(this.game);

  final _Sketch game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final correct = game.result == 'correct';
    final guesser = game.isDrawer ? game.partnerName : 'You';
    final next = game.nextDrawer;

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
              Text(correct ? '🎨' : '⏰', style: const TextStyle(fontSize: 56)),
              Text(
                correct ? '$guesser got it!' : 'Time\'s up',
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
            const TextSpan(text: 'The word was '),
            TextSpan(
              text: game.word ?? '?',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ]),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: SketchCanvas(strokes: game.strokes),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => game.send({'type': 'next', 'round': game.round}),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          child: Text(game.isLastRound
              ? 'See results'
              : next == game.me
                  ? 'Next: your turn to draw'
                  : 'Next: ${game.nameOf(next)} draws'),
        ),
      ],
    );
  }
}

class _ResultsPage extends StatelessWidget {
  const _ResultsPage(this.game);

  final _Sketch game;

  static (String, String) _verdict(int score, int rounds) {
    final ratio = rounds == 0 ? 0 : score / rounds;
    if (ratio >= 0.99) return ('🖼️', 'Masterpiece duo');
    if (ratio >= 0.6) return ('🎨', 'Great minds draw alike');
    if (ratio >= 0.3) return ('✏️', 'Getting the picture');
    return ('🙈', 'Abstract artists');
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
        Text('You guessed ${game.score} of ${game.rounds} drawings',
            textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        const SizedBox(height: 24),
        Card(
          child: Column(
            children: [
              for (final h in game.history)
                ListTile(
                  dense: true,
                  leading: Icon(
                    h['correct'] == true ? Icons.check_circle : Icons.timer_off,
                    color: h['correct'] == true
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                  ),
                  title: Text(h['word'] as String? ?? ''),
                  trailing: Text(
                      'drawn by ${game.nameOf(h['drawer'] as String? ?? '')}'),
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
