import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:game_core/game_core.dart';

import '../audio/sfx.dart';
import '../net/game_client.dart';
import '../theme/brand.dart';
import '../widgets/confetti.dart';
import '../widgets/game_ui.dart';
import '../widgets/player_avatar.dart';
import 'group_lobby.dart';

/// Hangman with a balloon: choose → guess → reveal, round after round,
/// then the podium.
class HangmanView extends StatelessWidget {
  const HangmanView({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final game = _Hang(client);
    final Widget page = switch (game.phase) {
      'choose' => _ChoosePage(game),
      'guess' => _GuessPage(game),
      'reveal' => _RevealPage(game),
      'done' => _ResultsPage(game),
      _ => _Lobby(game),
    };
    final celebrate = game.phase == 'done' ||
        (game.phase == 'reveal' && (game.gains[game.me] ?? 0) > 0);
    return Stack(
      children: [
        Positioned.fill(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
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
            ),
          ),
      ],
    );
  }
}

/// Typed reads over the raw state map.
class _Hang {
  _Hang(this.client);

  final GameClient client;

  Map<String, Object?> get state => client.state;
  String get phase => state['phase'] as String? ?? 'lobby';
  int get round => state['round'] as int? ?? 0;
  int get turnsEach =>
      state['turnsEach'] as int? ?? HangmanGame.defaultTurnsEach;
  String get me => client.playerId ?? '';
  int get maxMisses => state['maxMisses'] as int? ?? HangmanGame.maxMisses;

  List<String> get playerIds =>
      ((state['players'] as List?) ?? const []).cast<String>();

  PlayerInfo player(String id) => client.players.firstWhere(
        (p) => p.id == id,
        orElse: () => PlayerInfo(id: id, name: '?', connected: false),
      );
  String nameOf(String id) => player(id).name;
  String youOr(String id) => id == me ? 'You' : nameOf(id);

  String? get setter => state['setter'] as String?;
  bool get isSetter => setter == me;

  /// The answer: the setter's all along, everyone's from the reveal.
  String? get word => state['word'] as String?;

  /// The word as you see it while guessing, `_` for letters not found.
  String get masked => state['masked'] as String? ?? word ?? '';
  String? get category => state['category'] as String?;
  bool get custom => state['custom'] as bool? ?? false;

  Map<String, Object?> get suggestion =>
      Map<String, Object?>.from(state['suggestion'] as Map? ?? const {});

  /// Each guesser's progress this round. Others' letters are hidden.
  Map<String, Map<String, Object?>> get progress => {
        for (final e in ((state['progress'] as Map?) ?? const {}).entries)
          e.key as String: Map<String, Object?>.from(e.value as Map),
      };
  List<String> get guessers => [
        for (final id in playerIds)
          if (progress.containsKey(id)) id,
      ];
  bool get inRound => progress.containsKey(me);
  Map<String, Object?> get mine => progress[me] ?? const {};
  Set<String> get myLetters =>
      ((mine['letters'] as List?) ?? const []).cast<String>().toSet();
  int get myMisses => mine['misses'] as int? ?? 0;
  bool get mySolved => mine['solved'] == true;
  bool get myOut => mine['out'] == true;
  List<String> get solvers =>
      ((state['solvers'] as List?) ?? const []).cast<String>();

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

  (int, int) get roundProgress => HangmanGame.roundProgress(state);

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

  final _Hang game;

  @override
  State<_Lobby> createState() => _LobbyState();
}

class _LobbyState extends State<_Lobby> {
  late int _turns = widget.game.turnsEach;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    return GroupLobby(
      client: game.client,
      title: 'Hangman',
      description: 'Take turns setting a secret word. Everyone else guesses '
          'letters at the same time, each with their own balloon. Every '
          'wrong letter lets out some air; six and it pops!',
      minPlayers: const HangmanGame().minPlayers,
      maxPlayers: const HangmanGame().maxPlayers,
      onStart: () => game.send({'type': 'start', 'turnsEach': _turns}),
      settings: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Words each player sets', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              for (final n in HangmanGame.turnsEachOptions)
                ButtonSegment(value: n, label: Text('$n')),
            ],
            selected: {_turns},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _turns = s.first),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------

/// Round number, the phase's countdown and everyone's score.
class _Header extends StatelessWidget {
  const _Header({required this.game, this.total, this.ticks = false});

  final _Hang game;
  final Duration? total;

  /// Tick through the last seconds: for whoever the clock is running on.
  final bool ticks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scores = game.scores;
    final (played, all) = game.roundProgress;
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
              child: Text('Round $played of $all',
                  style: Brand.display(theme.textTheme.labelLarge, 600)),
            ),
            const Spacer(),
            if (total != null)
              CountdownText(endsAt: game.endsAt, total: total!, ticks: ticks),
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
                    highlighted: id == game.setter,
                    leadingIcon: id == game.setter ? Icons.edit_rounded : null,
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

/// "Hint: Animals", or a note that there is none.
class _HintChip extends StatelessWidget {
  const _HintChip({required this.game});

  final _Hang game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hint = game.category;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: Brand.violet.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text.rich(
          TextSpan(children: [
            const TextSpan(text: '💡 '),
            if (hint == null)
              const TextSpan(text: 'No hint this time')
            else ...[
              const TextSpan(text: 'Hint: '),
              TextSpan(
                  text: hint,
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ]),
          style: theme.textTheme.titleSmall,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The balloon
// ---------------------------------------------------------------------------

/// A balloon that loses air with every miss and bursts at the last one.
class _Balloon extends StatefulWidget {
  const _Balloon({
    required this.misses,
    required this.maxMisses,
    required this.popped,
    required this.color,
    this.width = 150,
    this.bob = false,
  });

  final int misses;
  final int maxMisses;
  final bool popped;
  final Color color;
  final double width;

  /// Float gently up and down. Only for the big balloon.
  final bool bob;

  @override
  State<_Balloon> createState() => _BalloonState();
}

class _BalloonState extends State<_Balloon> with TickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    value: widget.popped ? 1 : 0,
  );
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );
  late final AnimationController _bob = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  @override
  void initState() {
    super.initState();
    if (widget.bob && !widget.popped) _bob.repeat();
  }

  @override
  void didUpdateWidget(_Balloon old) {
    super.didUpdateWidget(old);
    if (widget.popped && !old.popped) {
      _bob.stop();
      _pop.forward(from: 0);
    } else if (widget.misses > old.misses) {
      _shake.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    _shake.dispose();
    _bob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.misses / max(1, widget.maxMisses)),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        builder: (context, deflate, _) => CustomPaint(
          size: Size(w, w * 1.45),
          painter: _BalloonPainter(
            deflate: deflate,
            color: widget.color,
            pop: _pop,
            shake: _shake,
            bob: _bob,
            string: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _BalloonPainter extends CustomPainter {
  _BalloonPainter({
    required this.deflate,
    required this.color,
    required this.pop,
    required this.shake,
    required this.bob,
    required this.string,
  }) : super(repaint: Listenable.merge([pop, shake, bob]));

  /// 0 full of air, 1 out of breaths.
  final double deflate;
  final Color color;
  final Animation<double> pop;
  final Animation<double> shake;
  final Animation<double> bob;
  final Color string;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final s = shake.value;
    final wobble = s == 0 ? 0.0 : sin(s * pi * 6) * (1 - s) * w * 0.05;
    final float = sin(bob.value * 2 * pi) * h * 0.015;
    final k = 1 - 0.42 * deflate;
    final rx = w * 0.36 * k;
    final ry = rx * 1.18;
    final cx = w / 2 + wobble;
    final cy = h * 0.34 + deflate * h * 0.14 + float;
    final knotY = cy + ry;
    final p = pop.value;

    final stringPaint = Paint()
      ..color = string.withValues(alpha: p > 0 ? 0.55 : 0.8)
      ..strokeWidth = max(1.2, w * 0.012)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // The string, swaying a little with the balloon.
    final top = Offset(cx, knotY + rx * 0.14);
    final end = Offset(w / 2, h - 2);
    canvas.drawPath(
      Path()
        ..moveTo(top.dx, top.dy)
        ..cubicTo(
          top.dx - w * 0.08 - wobble,
          top.dy + (end.dy - top.dy) * 0.35,
          end.dx + w * 0.08,
          top.dy + (end.dy - top.dy) * 0.65,
          end.dx,
          end.dy,
        ),
      stringPaint,
    );

    final knot = Path()
      ..moveTo(cx, knotY - 2)
      ..lineTo(cx - rx * 0.13, knotY + rx * 0.16)
      ..lineTo(cx + rx * 0.13, knotY + rx * 0.16)
      ..close();

    if (p > 0) {
      // Burst: a flash, then shreds of rubber flying out and fading.
      final rng = Random(7);
      if (p < 0.35) {
        canvas.drawCircle(
          Offset(cx, cy),
          rx * (0.8 + p * 2),
          Paint()..color = Colors.white.withValues(alpha: (0.35 - p) * 1.6),
        );
      }
      final shred = Paint()..color = color.withValues(alpha: (1 - p) * 0.95);
      for (var i = 0; i < 10; i++) {
        final a = i / 10 * 2 * pi + rng.nextDouble() * 0.5;
        final d = rx *
            (0.3 + 1.5 * Curves.easeOut.transform(p)) *
            (0.7 + rng.nextDouble() * 0.5);
        final at = Offset(cx + cos(a) * d, cy + sin(a) * d + p * p * h * 0.15);
        canvas.save();
        canvas.translate(at.dx, at.dy);
        canvas.rotate(a + p * 4);
        final len = rx * (0.18 + rng.nextDouble() * 0.16);
        canvas.drawPath(
          Path()
            ..moveTo(-len, 0)
            ..quadraticBezierTo(0, -len * 0.6, len, 0)
            ..quadraticBezierTo(0, len * 0.25, -len, 0),
          shred,
        );
        canvas.restore();
      }
      // What is left: the knot and a scrap of rubber.
      canvas.drawPath(knot, Paint()..color = color.withValues(alpha: 0.8));
      canvas.drawPath(
        Path()
          ..moveTo(cx - rx * 0.2, knotY - 2)
          ..quadraticBezierTo(cx, knotY - rx * 0.3, cx + rx * 0.22, knotY - 2)
          ..close(),
        Paint()..color = color.withValues(alpha: 0.8),
      );
      return;
    }

    final body = Path()
      ..moveTo(cx, knotY)
      ..cubicTo(cx - rx * 1.35, cy + ry * 0.55, cx - rx * 1.1, cy - ry * 1.05,
          cx, cy - ry)
      ..cubicTo(cx + rx * 1.1, cy - ry * 1.05, cx + rx * 1.35, cy + ry * 0.55,
          cx, knotY);
    final bounds = Rect.fromCenter(
        center: Offset(cx, cy), width: rx * 2.4, height: ry * 2.1);
    final hsl = HSLColor.fromColor(color);
    canvas.drawPath(
      body,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 0.95,
          colors: [
            hsl.withLightness(min(0.85, hsl.lightness + 0.2)).toColor(),
            color,
            hsl.withLightness(max(0.12, hsl.lightness - 0.22)).toColor(),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(bounds),
    );
    // Creases as the air goes out.
    if (deflate > 0.15) {
      final crease = Paint()
        ..color = Colors.black.withValues(alpha: 0.18 * deflate)
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1.0, w * 0.01)
        ..strokeCap = StrokeCap.round;
      for (final (dx, len) in [(-0.45, 0.35), (0.1, 0.45), (0.5, 0.3)]) {
        final x = cx + rx * dx;
        canvas.drawPath(
          Path()
            ..moveTo(x, knotY - ry * 0.15)
            ..quadraticBezierTo(x + rx * 0.12, knotY - ry * (0.15 + len / 2),
                x - rx * 0.04, knotY - ry * (0.15 + len)),
          crease,
        );
      }
    }
    // Shine.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx - rx * 0.42, cy - ry * 0.45),
        width: rx * 0.32,
        height: ry * 0.42,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.45 - 0.2 * deflate),
    );
    canvas.drawPath(knot, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BalloonPainter old) =>
      old.deflate != deflate || old.color != color || old.string != string;
}

/// One dot per breath left.
class _Breaths extends StatelessWidget {
  const _Breaths({required this.misses, required this.maxMisses});

  final int misses;
  final int maxMisses;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = max(0, maxMisses - misses);
    return Semantics(
      label: '$left of $maxMisses breaths left',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < maxMisses; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < left
                    ? Brand.mint
                    : theme.colorScheme.surfaceContainerHighest,
                border: Border.all(
                    color: i < left
                        ? Brand.mint
                        : theme.colorScheme.outlineVariant),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The word
// ---------------------------------------------------------------------------

/// The word as letter tiles, word by word so phrases wrap neatly. [missed]
/// letters (ones a player never found) show in red.
class _WordTiles extends StatelessWidget {
  const _WordTiles({required this.text, this.missed = const {}});

  final String text;
  final Set<String> missed;

  @override
  Widget build(BuildContext context) {
    final words = text.split(' ');
    return LayoutBuilder(builder: (context, c) {
      final longest = words.map((w) => w.length).fold(1, max);
      final tile = ((c.maxWidth - 6.0 * longest) / longest).clamp(18.0, 44.0);
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: tile * 0.7,
        runSpacing: 10,
        children: [
          for (final w in words)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < w.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _Tile(
                      char: w[i],
                      size: tile,
                      missed: missed.contains(w[i]),
                    ),
                  ),
              ],
            ),
        ],
      );
    });
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.char, required this.size, required this.missed});

  final String char;
  final double size;
  final bool missed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = Brand.display(theme.textTheme.headlineMedium, 700)
        ?.copyWith(fontSize: size * 0.62, height: 1);
    if (char == '-' || char == "'") {
      return SizedBox(
        width: size * 0.4,
        height: size * 1.2,
        child: Center(child: Text(char, style: style)),
      );
    }
    final hidden = char == '_';
    return Container(
      width: size,
      height: size * 1.2,
      decoration: BoxDecoration(
        color: hidden
            ? theme.colorScheme.surfaceContainer
            : (missed ? Brand.coral : Brand.violet).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(size * 0.2),
        border: Border(
          bottom: BorderSide(
            color: hidden
                ? theme.colorScheme.outline
                : (missed ? Brand.coral : Brand.violetLight),
            width: 3,
          ),
        ),
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        transitionBuilder: (child, a) => ScaleTransition(
          scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
          child: child,
        ),
        child: hidden
            ? const SizedBox.shrink(key: ValueKey('_'))
            : Text(char,
                key: ValueKey(char),
                style: style?.copyWith(color: missed ? Brand.coral : null)),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Keyboard
// ---------------------------------------------------------------------------

class _Keyboard extends StatelessWidget {
  const _Keyboard({
    required this.hits,
    required this.misses,
    required this.pending,
    required this.onKey,
  });

  final Set<String> hits;
  final Set<String> misses;
  final Set<String> pending;
  final ValueChanged<String> onKey;

  static const _rows = ['QWERTYUIOP', 'ASDFGHJKL', 'ZXCVBNM'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, c) {
      final key = min(46.0, (c.maxWidth - 10 * 6) / 10);
      return Column(
        children: [
          for (final row in _rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final l in row.split(''))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _Key(
                        letter: l,
                        width: key,
                        hit: hits.contains(l),
                        miss: misses.contains(l),
                        pending: pending.contains(l),
                        onTap: () => onKey(l),
                        theme: theme,
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.letter,
    required this.width,
    required this.hit,
    required this.miss,
    required this.pending,
    required this.onTap,
    required this.theme,
  });

  final String letter;
  final double width;
  final bool hit;
  final bool miss;
  final bool pending;
  final VoidCallback onTap;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final used = hit || miss || pending;
    final bg = hit
        ? Brand.mint
        : miss
            ? theme.colorScheme.surfaceContainerLow
            : theme.colorScheme.surfaceContainerHighest;
    final fg = hit
        ? Colors.white
        : miss
            ? theme.disabledColor
            : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      label:
          '$letter${hit ? ', in the word' : miss ? ', not in the word' : ''}',
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: used ? null : onTap,
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: width,
            height: width * 1.2,
            child: Center(
              child: Text(
                letter,
                style:
                    Brand.display(theme.textTheme.titleMedium, 700)?.copyWith(
                  color: fg,
                  fontSize: width * 0.45,
                  decoration: miss ? TextDecoration.lineThrough : null,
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
// Choosing the word
// ---------------------------------------------------------------------------

class _ChoosePage extends StatefulWidget {
  const _ChoosePage(this.game);

  final _Hang game;

  @override
  State<_ChoosePage> createState() => _ChoosePageState();
}

class _ChoosePageState extends State<_ChoosePage> {
  final _word = TextEditingController();
  final _hint = TextEditingController();
  String? _problem;

  @override
  void initState() {
    super.initState();
    Sfx.play(Sound.turnStart);
    if (widget.game.isSetter) Sfx.buzz(60);
  }

  @override
  void dispose() {
    _word.dispose();
    _hint.dispose();
    super.dispose();
  }

  void _useMine() {
    try {
      final word = HangmanGame.cleanWord(_word.text);
      widget.game.send({'type': 'set', 'word': word, 'category': _hint.text});
    } on IllegalAction catch (e) {
      setState(() => _problem = e.reason);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    final total = game.seconds('chooseSeconds', 45);
    final setter = game.setter ?? '';

    if (!game.isSetter) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(game: game, total: total),
          const SizedBox(height: 28),
          Center(
            child: _Balloon(
              misses: 0,
              maxMisses: game.maxMisses,
              popped: false,
              color: playerColor(game.me),
              width: 120,
              bob: true,
            ),
          ),
          const SizedBox(height: 16),
          PopIn(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                PlayerAvatar(id: setter, name: game.nameOf(setter), size: 30),
                const SizedBox(width: 8),
                Flexible(
                  child: Text('${game.nameOf(setter)} is picking a word…',
                      style: Brand.display(theme.textTheme.titleLarge, 600)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Get ready: everyone guesses at once, and each of you has your '
            'own balloon. Fewer misses and solving first score more.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      );
    }

    final pick = game.suggestion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(game: game, total: total, ticks: true),
        const SizedBox(height: 16),
        Text('Your turn to set the word',
            textAlign: TextAlign.center,
            style: Brand.display(theme.textTheme.headlineSmall, 700)),
        const SizedBox(height: 4),
        Text(
          'You score a point for every miss, but only if someone solves it. '
          'Tricky but fair wins!',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFEC4899), Color(0xFF8B5CF6)],
            ),
          ),
          child: Column(
            children: [
              Text(pick['category'] as String? ?? '',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(
                  pick['word'] as String? ?? '…',
                  key: ValueKey(pick['word']),
                  textAlign: TextAlign.center,
                  style: Brand.display(theme.textTheme.displaySmall, 700)
                      ?.copyWith(color: Colors.white, letterSpacing: 2),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () => game.send({'type': 'set'}),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF7C3AED),
                    ),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Use this word'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => game.send({'type': 'shuffle'}),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                    ),
                    icon: const Icon(Icons.shuffle_rounded),
                    label: const Text('Another'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('or write your own',
                  style: theme.textTheme.labelLarge
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _word,
          maxLength: HangmanGame.maxWordLength,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r"[A-Za-z '\-]")),
          ],
          decoration: InputDecoration(
            labelText: 'Word or short phrase',
            prefixIcon: const Icon(Icons.edit_rounded),
            errorText: _problem,
            counterText: '',
          ),
          onChanged: (_) {
            if (_problem != null) setState(() => _problem = null);
          },
          onSubmitted: (_) => _useMine(),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _hint,
          maxLength: HangmanGame.maxCategoryLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Hint (optional), e.g. "A city"',
            prefixIcon: Icon(Icons.lightbulb_outline),
            counterText: '',
          ),
          onSubmitted: (_) => _useMine(),
        ),
        const SizedBox(height: 12),
        FilledButton.tonal(
          onPressed: _useMine,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('Use my word'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Guessing
// ---------------------------------------------------------------------------

class _GuessPage extends StatefulWidget {
  const _GuessPage(this.game);

  final _Hang game;

  @override
  State<_GuessPage> createState() => _GuessPageState();
}

class _GuessPageState extends State<_GuessPage> {
  final _solve = TextEditingController();
  final _solveFocus = FocusNode();
  final _keys = FocusNode();
  final _pending = <String>{};
  bool _solving = false;

  late int _misses = widget.game.myMisses;
  late int _found = _foundCount(widget.game);
  late int _solvers = widget.game.solvers.length;
  late bool _solved = widget.game.mySolved;

  static int _foundCount(_Hang g) =>
      g.masked.split('').where((c) => c != '_').length;

  @override
  void initState() {
    super.initState();
    Sfx.play(Sound.reveal);
  }

  @override
  void didUpdateWidget(_GuessPage old) {
    super.didUpdateWidget(old);
    final game = widget.game;
    _pending.removeWhere(game.myLetters.contains);
    final found = _foundCount(game);
    if (game.inRound) {
      if (game.myOut && game.myMisses > _misses) {
        Sfx.play(Sound.burst);
        Sfx.buzz(120);
      } else if (game.mySolved && !_solved) {
        Sfx.play(Sound.correct);
        Sfx.buzz(60);
        _solving = false;
      } else if (game.myMisses > _misses) {
        Sfx.play(Sound.wrong);
      } else if (found > _found) {
        Sfx.play(Sound.close);
      }
    }
    final newSolvers = game.solvers.skip(_solvers).where((p) => p != game.me);
    if (newSolvers.isNotEmpty && !game.mySolved) Sfx.play(Sound.pop);
    if (newSolvers.isNotEmpty && game.isSetter) Sfx.play(Sound.pop);
    _misses = game.myMisses;
    _solved = game.mySolved;
    _found = found;
    _solvers = game.solvers.length;
  }

  @override
  void dispose() {
    _solve.dispose();
    _solveFocus.dispose();
    _keys.dispose();
    super.dispose();
  }

  bool get _canGuess {
    final g = widget.game;
    return g.inRound && !g.mySolved && !g.myOut;
  }

  void _letter(String l) {
    if (!_canGuess ||
        _pending.contains(l) ||
        widget.game.myLetters.contains(l)) {
      return;
    }
    setState(() => _pending.add(l));
    widget.game.send({'type': 'letter', 'letter': l});
  }

  void _sendSolve() {
    final text = _solve.text.trim();
    if (text.isEmpty || !_canGuess) return;
    widget.game.send({'type': 'solve', 'text': text});
    _solve.clear();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _solveFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    final c = event.character;
    if (c != null && RegExp(r'^[a-zA-Z]$').hasMatch(c)) {
      _letter(c.toUpperCase());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final total = game.seconds('guessSeconds', 120);
    final Widget body;
    if (game.isSetter) {
      body = _SetterWatch(game: game);
    } else if (!game.inRound) {
      body = _Watching(game: game);
    } else {
      body = _playing(context);
    }
    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Once everyone is done, the clock is just the short pause
          // before the reveal: hide it.
          _Header(
            game: game,
            total: game.state['finished'] == true ? null : total,
            ticks: _canGuess,
          ),
          const SizedBox(height: 12),
          body,
        ],
      ),
    );
  }

  Widget _playing(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    final mine = game.myLetters;
    final hits = {
      for (final l in mine)
        if (game.masked.contains(l)) l,
    };
    final misses = mine.difference(hits);
    final missed = game.myOut
        ? HangmanGame.lettersIn(game.masked).difference(mine)
        : const <String>{};
    final others = game.guessers.where((id) => id != game.me).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HintChip(game: game),
        const SizedBox(height: 8),
        Center(
          child: Stack(
            alignment: Alignment.center,
            children: [
              _Balloon(
                misses: game.myMisses,
                maxMisses: game.maxMisses,
                popped: game.myOut,
                color: playerColor(game.me),
                width: 120,
                bob: !game.mySolved,
              ),
              if (game.myOut)
                PopIn(
                  child: Text('POP!',
                      style: Brand.display(theme.textTheme.displaySmall, 800)
                          ?.copyWith(color: Brand.coral)),
                ),
              if (game.mySolved)
                const PopIn(child: Text('🎉', style: TextStyle(fontSize: 44))),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Center(
            child: _Breaths(misses: game.myMisses, maxMisses: game.maxMisses)),
        const SizedBox(height: 14),
        _WordTiles(text: game.masked, missed: missed),
        const SizedBox(height: 16),
        if (game.mySolved)
          _StatusCard(
            emoji: '🎈',
            title: game.solvers.first == game.me
                ? 'Solved it first!'
                : 'Solved it!',
            text: 'With ${game.myMisses} '
                '${game.myMisses == 1 ? 'miss' : 'misses'}. Points come at '
                'the end of the round.',
            color: Brand.mint,
          )
        else if (game.myOut)
          _StatusCard(
            emoji: '💥',
            title: 'Your balloon popped',
            text: others.any((id) {
              final p = game.progress[id] ?? const {};
              return p['solved'] != true && p['out'] != true;
            })
                ? 'The red letters are the ones you missed. '
                    'Watch how the others do.'
                : 'The red letters are the ones you missed.',
            color: Brand.coral,
          )
        else ...[
          _Keyboard(
            hits: hits,
            misses: misses,
            pending: _pending,
            onKey: _letter,
          ),
          const SizedBox(height: 6),
          if (_solving)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _solve,
                    focusNode: _solveFocus,
                    autofocus: true,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      hintText: 'The whole answer',
                      helperText: 'A wrong answer costs '
                          '${HangmanGame.wrongSolveCost} breaths',
                      prefixIcon: const Icon(Icons.lightbulb_outline),
                    ),
                    onSubmitted: (_) => _sendSolve(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sendSolve,
                  iconSize: 26,
                  icon: const Icon(Icons.send_rounded),
                  tooltip: 'Solve',
                ),
                IconButton(
                  onPressed: () {
                    setState(() => _solving = false);
                    _keys.requestFocus();
                  },
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Back to letters',
                ),
              ],
            )
          else
            Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _solving = true),
                icon: const Icon(Icons.lightbulb_outline),
                label: const Text('I know it! Solve the whole thing'),
              ),
            ),
        ],
        if (others.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('Everyone else',
              style: Brand.display(theme.textTheme.titleMedium, 600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final id in others)
                _GuesserCard(game: game, id: id, showLetters: false),
            ],
          ),
        ],
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.emoji,
    required this.title,
    required this.text,
    required this.color,
  });

  final String emoji;
  final String title;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopIn(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Row(
          children: [
            Text(emoji, style: const TextStyle(fontSize: 30)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: Brand.display(theme.textTheme.titleMedium, 700)),
                  Text(text, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A guesser's little balloon, misses and where they are at. The setter
/// also sees the letters they have tried.
class _GuesserCard extends StatelessWidget {
  const _GuesserCard({
    required this.game,
    required this.id,
    required this.showLetters,
  });

  final _Hang game;
  final String id;
  final bool showLetters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = game.progress[id] ?? const {};
    final misses = p['misses'] as int? ?? 0;
    final solved = p['solved'] == true;
    final out = p['out'] == true;
    final letters = ((p['letters'] as List?) ?? const []).cast<String>();
    final word = game.word ?? '';
    final status = solved
        ? (p['order'] == 0 ? 'Solved first! 🎉' : 'Solved 🎉')
        : out
            ? 'Popped 💥'
            : '$misses ${misses == 1 ? 'miss' : 'misses'}';
    return Container(
      width: showLetters ? double.infinity : 160,
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
      decoration: BoxDecoration(
        color: solved
            ? Brand.mint.withValues(alpha: 0.14)
            : theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          _Balloon(
            misses: misses,
            maxMisses: game.maxMisses,
            popped: out,
            color: playerColor(id),
            width: 34,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(game.youOr(id),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                        color: game.player(id).connected
                            ? null
                            : theme.disabledColor)),
                Text(status, style: theme.textTheme.bodySmall),
                if (showLetters && letters.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 3,
                    runSpacing: 3,
                    children: [
                      for (final l in letters)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: word.contains(l)
                                ? Brand.mint
                                : theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(l,
                              style: theme.textTheme.labelMedium?.copyWith(
                                  color: word.contains(l)
                                      ? Colors.white
                                      : theme.colorScheme.onSurfaceVariant,
                                  decoration: word.contains(l)
                                      ? null
                                      : TextDecoration.lineThrough)),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The setter's view while the others guess: the word and everyone's go.
class _SetterWatch extends StatelessWidget {
  const _SetterWatch({required this.game});

  final _Hang game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Your word',
            textAlign: TextAlign.center, style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        _WordTiles(text: game.word ?? ''),
        const SizedBox(height: 8),
        _HintChip(game: game),
        const SizedBox(height: 18),
        Text('Watch them guess',
            style: Brand.display(theme.textTheme.titleMedium, 600)),
        const SizedBox(height: 8),
        for (final id in game.guessers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _GuesserCard(game: game, id: id, showLetters: true),
          ),
      ],
    );
  }
}

/// For someone who joined mid-round.
class _Watching extends StatelessWidget {
  const _Watching({required this.game});

  final _Hang game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('You joined mid-round. Watch this one; you\'re in from the next.',
            textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        _HintChip(game: game),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in game.guessers)
              _GuesserCard(game: game, id: id, showLetters: false),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Reveal
// ---------------------------------------------------------------------------

class _RevealPage extends StatelessWidget {
  const _RevealPage(this.game);

  final _Hang game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last =
        game.history.isEmpty ? const <String, Object?>{} : game.history.last;
    final setter = last['setter'] as String? ?? '';
    final results = <String, Map<String, Object?>>{
      for (final e in ((last['progress'] as Map?) ?? const {}).entries)
        e.key as String: Map<String, Object?>.from(e.value as Map),
    };
    final gains = game.gains;
    final after = game.scores;
    final before = {
      for (final e in after.entries) e.key: e.value - (gains[e.key] ?? 0),
    };
    final (played, total) = game.roundProgress;
    final voided = game.state['result'] == 'void';
    final anySolved = results.values.any((r) => r['solved'] == true);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayOnce(
          sound: (gains[game.me] ?? 0) > 0 ? Sound.correct : Sound.reveal,
          buzz: (gains[game.me] ?? 0) > 0,
        ),
        Text('Round $played of $total',
            textAlign: TextAlign.center, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Text('The word was',
            textAlign: TextAlign.center,
            style: Brand.display(theme.textTheme.titleLarge, 500)),
        const SizedBox(height: 10),
        PopIn(child: _WordTiles(text: game.word ?? '')),
        const SizedBox(height: 8),
        Text(
          [
            if (game.category != null) game.category!,
            game.custom
                ? 'set by ${game.youOr(setter)}'
                : 'picked for ${game.youOr(setter)}',
          ].join(' · '),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 14),
        if (voided)
          Text('The setter left, so this round doesn\'t count.',
              textAlign: TextAlign.center, style: theme.textTheme.titleMedium)
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final id in game.playerIds)
                    if (results.containsKey(id))
                      _ResultRow(
                        game: game,
                        id: id,
                        line: results[id]!['solved'] == true
                            ? 'Solved with ${results[id]!['misses']} '
                                '${results[id]!['misses'] == 1 ? 'miss' : 'misses'}'
                            : (results[id]!['misses'] as int? ?? 0) >=
                                    game.maxMisses
                                ? 'Balloon popped 💥'
                                : 'Ran out of time',
                        gain: gains[id] ?? 0,
                      ),
                  if (setter.isNotEmpty)
                    _ResultRow(
                      game: game,
                      id: setter,
                      line: anySolved
                          ? 'Set the word ✏️'
                          : 'Set the word. Nobody got it, so no points',
                      gain: gains[setter] ?? 0,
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
          label: played >= total ? 'See the winners' : 'Next round',
          endsAt: game.endsAt,
          onPressed: () => game.send({'type': 'next', 'round': game.round}),
        ),
      ],
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.game,
    required this.id,
    required this.line,
    required this.gain,
  });

  final _Hang game;
  final String id;
  final String line;
  final int gain;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      leading: PlayerAvatar(id: id, name: game.nameOf(id)),
      title: Text(game.youOr(id), style: theme.textTheme.titleSmall),
      subtitle: Text(line),
      trailing: Text(
        gain > 0 ? '+$gain' : '0',
        style: Brand.display(theme.textTheme.titleMedium, 700)?.copyWith(
            color: gain > 0 ? Brand.mint : theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Results
// ---------------------------------------------------------------------------

class _ResultsPage extends StatelessWidget {
  const _ResultsPage(this.game);

  final _Hang game;

  @override
  Widget build(BuildContext context) {
    final solves = <String, int>{};
    final pops = <String, int>{};
    final missesCaused = <String, int>{};
    for (final h in game.history) {
      if (h['result'] == 'void') continue;
      final progress = (h['progress'] as Map?) ?? const {};
      var misses = 0;
      var anySolved = false;
      progress.forEach((id, v) {
        final r = v as Map;
        final n = r['misses'] as int? ?? 0;
        misses += n;
        if (r['solved'] == true) {
          anySolved = true;
          solves[id as String] = (solves[id] ?? 0) + 1;
        } else if (n >= game.maxMisses) {
          pops[id as String] = (pops[id] ?? 0) + 1;
        }
      });
      final setter = h['setter'] as String?;
      if (setter != null && anySolved) {
        missesCaused[setter] = (missesCaused[setter] ?? 0) + misses;
      }
    }

    String? best(Map<String, int> counts) => counts.isEmpty
        ? null
        : counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;

    final awards = <Award>[];
    final solver = best(solves);
    if (solver != null) {
      final n = solves[solver]!;
      awards.add(Award(
        emoji: '🎯',
        title: 'Word wizard',
        playerId: solver,
        detail: 'Solved $n ${n == 1 ? 'word' : 'words'}',
      ));
    }
    final trickster = best(missesCaused);
    if (trickster != null && missesCaused[trickster]! > 0) {
      final n = missesCaused[trickster]!;
      awards.add(Award(
        emoji: '🧩',
        title: 'Tricky setter',
        playerId: trickster,
        detail: 'Their words caused $n ${n == 1 ? 'miss' : 'misses'}',
      ));
    }

    return ResultsBoard(
      order: game.playerIds,
      scores: game.scores,
      me: game.me,
      nameOf: game.nameOf,
      awards: awards,
      subtitleOf: (id) {
        final s = solves[id] ?? 0;
        final p = pops[id] ?? 0;
        return '$s solved · $p ${p == 1 ? 'balloon' : 'balloons'} popped';
      },
      onPlayAgain: () =>
          game.send({'type': 'start', 'turnsEach': game.turnsEach}),
    );
  }
}
