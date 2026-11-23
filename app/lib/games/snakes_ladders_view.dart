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

/// Snakes and Ladders (Moksha Patam): lobby → playing → done.
class SnakesLaddersView extends StatelessWidget {
  const SnakesLaddersView({super.key, required this.client});

  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final game = _Snl(client);
    final Widget page = switch (game.phase) {
      'playing' => _PlayingPage(game),
      'done' => _DonePage(game),
      _ => _Lobby(game),
    };
    return Stack(
      children: [
        Positioned.fill(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: KeyedSubtree(
                  key: ValueKey('${game.phase}-${game.gameNumber}'),
                  child: page,
                ),
              ),
            ),
          ),
        ),
        if (game.phase == 'done')
          Positioned.fill(
            child: ConfettiBurst(
                key: ValueKey('confetti-${game.gameNumber}'), count: 160),
          ),
      ],
    );
  }
}

/// Typed reads over the raw state map.
class _Snl {
  _Snl(this.client);

  final GameClient client;

  Map<String, Object?> get state => client.state;
  String get phase => state['phase'] as String? ?? 'lobby';
  int get gameNumber => state['game'] as int? ?? 0;
  int get move => state['move'] as int? ?? 0;
  String get me => client.playerId ?? '';
  String? get turn => state['turn'] as String?;
  bool get myTurn => phase == 'playing' && turn == me;
  String? get winner => state['winner'] as String?;

  List<String> get playerIds =>
      ((state['players'] as List?) ?? const []).cast<String>();

  PlayerInfo player(String id) => client.players.firstWhere(
        (p) => p.id == id,
        orElse: () => PlayerInfo(id: id, name: '?', connected: false),
      );
  String nameOf(String id) => player(id).name;
  String youOr(String id) => id == me ? 'You' : nameOf(id);

  Map<String, int> _ints(Object? m) => {
        for (final e in ((m as Map?) ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      };
  Map<String, int> get positions => _ints(state['positions']);
  Map<String, int> get wins => _ints(state['wins']);
  Map<String, int> statsOf(String id) =>
      _ints(((state['stats'] as Map?) ?? const {})[id]);

  Map<String, Object?>? get lastRoll {
    final r = state['lastRoll'];
    return r is Map ? Map<String, Object?>.from(r) : null;
  }

  Duration get rollTime =>
      Duration(seconds: state['rollSeconds'] as int? ?? 15);
  DateTime? get endsAt => client.timerEndsAt;

  void send(Map<String, Object?> action) => client.sendAction(action);
}

// ---------------------------------------------------------------------------
// Lobby
// ---------------------------------------------------------------------------

class _Lobby extends StatelessWidget {
  const _Lobby(this.game);

  final _Snl game;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupLobby(
          client: game.client,
          title: 'Snakes and Ladders',
          description: 'Roll a 1 to get on the board, then race to square '
              '100. Ladders are virtues that lift you up; snakes are vices '
              'that swallow you. Land on someone to send them home!',
          minPlayers: const SnakesLaddersGame().minPlayers,
          maxPlayers: const SnakesLaddersGame().maxPlayers,
          onStart: () => game.send({'type': 'start'}),
        ),
        const SizedBox(height: 20),
        const _OriginCard(),
        const SizedBox(height: 12),
        const _RulesCard(),
      ],
    );
  }
}

class _OriginCard extends StatelessWidget {
  const _OriginCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('🇮🇳', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Text('From India: Moksha Patam',
                    style: Brand.display(theme.textTheme.titleMedium, 700)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Long before it was a children\'s race, Snakes and Ladders was '
              'Moksha Patam, a game played in India for centuries to teach '
              'about karma. Good deeds were ladders that carried you toward '
              'moksha, liberation, at the top of the board; bad deeds were '
              'snakes that sent you back to be reborn lower down. Board '
              'makers painted each square with a virtue or a vice. British '
              'families brought the game home in the late 1800s, kept the '
              'snakes and ladders, and dropped the lessons.',
              style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

class _RulesCard extends StatelessWidget {
  const _RulesCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget rule(String emoji, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 28, child: Text(emoji)),
              Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
            ],
          ),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('How to play',
                style: Brand.display(theme.textTheme.titleMedium, 700)),
            const SizedBox(height: 8),
            rule(
                '🎲',
                'Roll and move. Everyone starts off the board and needs '
                    'a 1 to get on.'),
            rule('🪜', 'Land at the foot of a ladder to climb it.'),
            rule(
                '🐍',
                'Land on a snake\'s head and it swallows you, all '
                    'the way down to its tail.'),
            rule(
                '💥',
                'Land on another player and they go back to the '
                    'start (and need a 1 again).'),
            rule(
                '6️⃣',
                'A 1 or a 6 rolls again, but three of those in a row loses '
                    'the turn.'),
            rule(
                '🎯',
                'Land on 100 exactly. Too big a roll bounces you '
                    'back.'),
            rule('⏱️', 'Take too long and the die rolls itself.'),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Playing
// ---------------------------------------------------------------------------

class _PlayingPage extends StatefulWidget {
  const _PlayingPage(this.game);

  final _Snl game;

  @override
  State<_PlayingPage> createState() => _PlayingPageState();
}

class _PlayingPageState extends State<_PlayingPage> {
  final _keys = FocusNode();

  /// The roll whose move has finished showing, so its story can be told.
  int _settledMove = -1;

  /// While a token is still moving, the die waits.
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _settledMove = widget.game.move;
  }

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback change) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(change);
    });
  }

  void _roll() {
    final game = widget.game;
    if (!game.myTurn || _moving) return;
    game.send({'type': 'roll'});
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.space ||
            event.logicalKey == LogicalKeyboardKey.enter)) {
      _roll();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = widget.game;
    final turn = game.turn ?? '';
    final last = game.lastRoll;
    final height = MediaQuery.sizeOf(context).height;

    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Players(game: game),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, c) {
            final size = min(c.maxWidth, max(300.0, height - 300));
            return Center(
              child: _Board(
                size: size,
                game: game,
                // The board reports from inside a build, so wait for the
                // frame to finish before rebuilding this page.
                onMoving: (moving) => _afterFrame(() {
                  if (moving != _moving) _moving = moving;
                }),
                onSettled: (move) => _afterFrame(() => _settledMove = move),
              ),
            );
          }),
          const SizedBox(height: 12),
          Row(
            children: [
              _Die(
                value: last?['die'] as int?,
                rollKey: last == null ? -1 : game.move,
                color: last == null
                    ? Brand.violet
                    : playerColor(last['by'] as String? ?? ''),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: _Story(
                        key: ValueKey(_settledMove),
                        game: game,
                        roll: _settledMove == game.move ? last : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        PlayerAvatar(
                            id: turn, name: game.nameOf(turn), size: 22),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            game.myTurn
                                ? 'Your turn'
                                : '${game.nameOf(turn)}\'s turn',
                            overflow: TextOverflow.ellipsis,
                            style:
                                Brand.display(theme.textTheme.titleMedium, 700),
                          ),
                        ),
                        const SizedBox(width: 8),
                        CountdownText(
                          endsAt: game.endsAt,
                          total: game.rollTime,
                          ticks: game.myTurn,
                          tickFrom: 5,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (game.myTurn)
            PopIn(
              key: ValueKey('roll-${game.move}'),
              child: FilledButton.icon(
                onPressed: _moving ? null : _roll,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 54),
                  backgroundColor: playerColor(game.me),
                  foregroundColor: Colors.white,
                ),
                icon: const Text('🎲', style: TextStyle(fontSize: 22)),
                label: Text(
                  last != null &&
                          last['by'] == game.me &&
                          SnakesLaddersGame.rollsAgain(last['die'] as int? ?? 0)
                      ? 'Rolled a ${last['die']}! Roll again'
                      : 'Roll the die',
                  style: Brand.display(theme.textTheme.titleMedium, 700)
                      ?.copyWith(color: Colors.white),
                ),
              ),
            )
          else
            Text(
              'Waiting for ${game.nameOf(turn)} to roll…',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

/// Everyone's token, square and wins; the player on turn is highlighted.
class _Players extends StatelessWidget {
  const _Players({required this.game});

  final _Snl game;

  @override
  Widget build(BuildContext context) {
    final positions = game.positions;
    final wins = game.wins;
    return SizedBox(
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
                highlighted: id == game.turn,
                dimmed: !game.player(id).connected,
                trailing: Text([
                  '${positions[id] ?? 0}',
                  if ((wins[id] ?? 0) > 0) '🏆${wins[id]}',
                ].join(' ')),
              ),
            ),
        ],
      ),
    );
  }
}

/// What the last roll did, in words, once the token has finished moving.
class _Story extends StatelessWidget {
  const _Story({super.key, required this.game, required this.roll});

  final _Snl game;
  final Map<String, Object?>? roll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = roll;
    if (r == null) {
      return Text(game.lastRoll == null ? 'Roll to start the race!' : '…',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant));
    }
    final by = r['by'] as String? ?? '';
    final who = game.youOr(by);
    final die = r['die'];
    final via = r['via'] as Map?;
    final auto = r['auto'] == true ? ' (rolled for them)' : '';
    final bumped = ((r['bumped'] as List?) ?? const []).cast<String>();
    final bumpNote = bumped.isEmpty
        ? ''
        : ' Knocked ${bumped.map((id) => id == game.me ? 'you' : game.nameOf(id)).join(' and ')} back to the '
            'start!';
    final String text;
    Color? color;
    if (r['forfeit'] == true) {
      text = '$who rolled a 1 or a 6 three times in a row. Turn lost!';
      color = Brand.coral;
    } else if (r['stuck'] == true) {
      text = '$who rolled $die$auto. A 1 is needed to start.'
          '${SnakesLaddersGame.rollsAgain(die as int? ?? 0) ? ' Roll again!' : ''}';
    } else if (via != null) {
      final ladder = via['kind'] == 'ladder';
      text = ladder
          ? '🪜 ${via['name']}! $who rolled $die$auto and climbed '
              'from ${via['at']} to ${r['to']}.$bumpNote'
          : '🐍 ${via['name']}! $who rolled $die$auto and got swallowed '
              'at ${via['at']}, out at ${r['to']}.$bumpNote';
      color = ladder ? Brand.mint : Brand.coral;
    } else if (r['bounced'] == true) {
      text = '$who rolled $die$auto: too far! Bounced back to ${r['to']}.'
          '$bumpNote';
    } else {
      text = '$who rolled $die$auto and moved to ${r['to']}.$bumpNote'
          '${SnakesLaddersGame.rollsAgain(die as int? ?? 0) ? ' Roll again!' : ''}';
    }
    if (bumped.isNotEmpty && color == null) color = Brand.sun;
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: color,
        fontWeight: color == null ? null : FontWeight.w700,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The die
// ---------------------------------------------------------------------------

class _Die extends StatefulWidget {
  const _Die({required this.value, required this.rollKey, required this.color});

  final int? value;

  /// Changes with every roll, to throw the die again.
  final int rollKey;
  final Color color;

  /// How long a throw takes; the token waits for the die to land.
  static const rollTime = Duration(milliseconds: 1150);

  static const size = 58.0;

  @override
  State<_Die> createState() => _DieState();
}

/// A real cube in 3D: six faces placed around the centre, turned as one.
/// A throw tosses it up, tumbles it over all three axes, and lands it with
/// a bounce showing the number rolled.
class _DieState extends State<_Die> with SingleTickerProviderStateMixin {
  late final AnimationController _throw =
      AnimationController(vsync: this, duration: _Die.rollTime)
        ..addListener(_maybeClack);
  final _random = Random();

  /// Turns (about x, y, z) the die starts the throw with, on top of the
  /// resting turn for the number it lands on.
  (double, double, double) _spin = (0, 0, 0);
  bool _clacked = false;

  /// How each face sits on the cube, before the cube itself is turned.
  /// Opposite faces add up to 7, as on a real die.
  static final _faces = <int, Matrix4>{
    1: Matrix4.identity(),
    6: Matrix4.rotationY(pi),
    2: Matrix4.rotationY(-pi / 2),
    5: Matrix4.rotationY(pi / 2),
    3: Matrix4.rotationX(-pi / 2),
    4: Matrix4.rotationX(pi / 2),
  };

  /// The cube's turn (about x, y) that brings [value] to the front.
  static (double, double) _resting(int value) => switch (value) {
        6 => (0, pi),
        2 => (0, pi / 2),
        5 => (0, -pi / 2),
        3 => (pi / 2, 0),
        4 => (-pi / 2, 0),
        _ => (0, 0),
      };

  @override
  void didUpdateWidget(_Die old) {
    super.didUpdateWidget(old);
    if (widget.rollKey != old.rollKey && widget.value != null) {
      double turns() =>
          (1 + _random.nextInt(2)) * 2 * pi * (_random.nextBool() ? 1 : -1) +
          (_random.nextDouble() - 0.5) * 1.2;
      _spin = (turns(), turns(), turns() * 0.5);
      _clacked = false;
      Sfx.play(Sound.dice);
      _throw.forward(from: 0);
    }
  }

  void _maybeClack() {
    if (!_clacked && _throw.value > 0.72) {
      _clacked = true;
      Sfx.play(Sound.vote);
    }
  }

  @override
  void dispose() {
    _throw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const size = _Die.size;
    const half = size / 2;
    return SizedBox(
      width: size + 16,
      height: size + 16,
      child: AnimatedBuilder(
        animation: _throw,
        builder: (context, _) {
          final t = _throw.isAnimating ? _throw.value : 1.0;
          // Tumble fast, then settle: the spin left shrinks to nothing.
          final left = 1 - Curves.easeOutCubic.transform(t);
          final (rx, ry) = _resting(widget.value ?? 1);
          final (sx, sy, sz) = _spin;
          // A slight tilt even at rest, so it reads as a cube.
          final cube = Matrix4.identity()
            ..setEntry(3, 2, 0.0022)
            ..rotateX(0.32)
            ..rotateY(0.38)
            ..rotateX(rx + sx * left)
            ..rotateY(ry + sy * left)
            ..rotateZ(sz * left);

          // Up in the air and down, with a small bounce on landing.
          final double lift;
          if (t < 0.7) {
            lift = sin(t / 0.7 * pi) * 34;
          } else {
            lift = sin((t - 0.7) / 0.3 * pi) * 7;
          }

          // Draw only the faces turned toward the viewer, farthest first.
          final faces = <(double, Widget)>[];
          _faces.forEach((value, place) {
            final m = cube.multiplied(place)
              ..translateByDouble(0.0, 0.0, -half, 1.0);
            // Where the face's outward normal points after turning: the
            // face is seen when it points toward the viewer (negative z).
            final rot = (cube.clone()..setEntry(3, 2, 0)).multiplied(place);
            final nz = -rot.entry(2, 2);
            if (nz >= -0.02) return;
            final depth = m.entry(2, 3);
            final light = (-nz).clamp(0.0, 1.0);
            faces.add((
              depth,
              Transform(
                alignment: Alignment.center,
                transform: m,
                child: _Face(
                  value: value,
                  color: widget.color,
                  shade: 1 - light,
                ),
              ),
            ));
          });
          faces.sort((a, b) => b.$1.compareTo(a.$1));

          final shadow = 1 - (lift / 40).clamp(0.0, 0.7);
          return Opacity(
            opacity: widget.value == null ? 0.55 : 1,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  bottom: 2,
                  child: Container(
                    width: size * 0.9 * shadow,
                    height: 8 * shadow,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35 * shadow),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                Transform.translate(
                  offset: Offset(0, -lift),
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: Stack(children: [for (final f in faces) f.$2]),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One face of the die: white with dark pips, edged in the roller's
/// colour. [shade] darkens faces turned away from the light.
class _Face extends StatelessWidget {
  const _Face({required this.value, required this.color, this.shade = 0});

  final int value;
  final Color color;
  final double shade;

  static const _pips = {
    1: [(1, 1)],
    2: [(0, 0), (2, 2)],
    3: [(0, 0), (1, 1), (2, 2)],
    4: [(0, 0), (0, 2), (2, 0), (2, 2)],
    5: [(0, 0), (0, 2), (1, 1), (2, 0), (2, 2)],
    6: [(0, 0), (0, 2), (1, 0), (1, 2), (2, 0), (2, 2)],
  };

  @override
  Widget build(BuildContext context) {
    const size = _Die.size;
    final pips = _pips[value] ?? const [];
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(size * 0.15),
      decoration: BoxDecoration(
        color: Color.lerp(Colors.white, const Color(0xFF9CA3AF), shade * 0.8),
        borderRadius: BorderRadius.circular(size * 0.18),
        border: Border.all(
            color: Color.lerp(color, Colors.black, shade * 0.4)!, width: 2.5),
      ),
      child: Stack(
        children: [
          for (final (r, c) in pips)
            Align(
              alignment: Alignment(c - 1.0, r - 1.0),
              child: Container(
                width: size * 0.17,
                height: size * 0.17,
                decoration: BoxDecoration(
                  color: value == 1
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF1F1147),
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The board
// ---------------------------------------------------------------------------

/// Where squares sit: 1 at the bottom left, rows snaking up to 100 at the
/// top left. Square 0 is the start strip below the board.
class _Geometry {
  _Geometry(this.size) : cell = size / 10;

  final double size;
  final double cell;

  /// The extra strip under the board where tokens wait to start.
  double get startStrip => cell * 0.9;

  Offset center(int square) {
    if (square <= 0) return Offset(cell * 1.6, size + startStrip / 2);
    final i = square - 1;
    final row = i ~/ 10;
    final col = row.isEven ? i % 10 : 9 - i % 10;
    return Offset((col + 0.5) * cell, (9 - row + 0.5) * cell);
  }
}

class _Board extends StatefulWidget {
  const _Board({
    required this.size,
    required this.game,
    required this.onMoving,
    required this.onSettled,
  });

  final double size;
  final _Snl game;
  final ValueChanged<bool> onMoving;
  final ValueChanged<int> onSettled;

  @override
  State<_Board> createState() => _BoardState();
}

/// Where the moving token is, how big, and whether it shows.
typedef _Pose = ({Offset at, double scale});

class _BoardState extends State<_Board> with SingleTickerProviderStateMixin {
  static const _hop = Duration(milliseconds: 230);
  static const _climb = Duration(milliseconds: 750);
  static const _swallow = Duration(milliseconds: 1900);
  static const _bump = Duration(milliseconds: 700);

  late final AnimationController _anim = AnimationController(vsync: this)
    ..addListener(_onTick)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _finish();
    });

  int _shownMove = -1;
  String? _mover;

  /// The squares the moving token passes through, one per hop.
  List<int> _steps = const [];

  /// Where a snake or ladder takes it at the end, if anywhere.
  int? _jumpTo;
  String? _jumpKind;

  /// Players knocked back to the start by this move, and from where.
  List<String> _bumped = const [];
  int _bumpedFrom = 0;
  final _sounded = <String>{};

  @override
  void initState() {
    super.initState();
    _shownMove = widget.game.move;
  }

  @override
  void didUpdateWidget(_Board old) {
    super.didUpdateWidget(old);
    final game = widget.game;
    if (game.move == _shownMove) return;
    _shownMove = game.move;
    final r = game.lastRoll;
    if (r == null || r['forfeit'] == true || r['from'] == null) {
      widget.onSettled(game.move);
      return;
    }
    _start(r);
  }

  void _start(Map<String, Object?> r) {
    final from = r['from'] as int;
    final die = r['die'] as int;
    final via = r['via'] as Map?;
    _sounded.clear();
    if (r['stuck'] == true) {
      // Nothing moves: just let the die land before telling the story.
      _mover = null;
      _steps = const [];
      _jumpTo = null;
      _jumpKind = null;
      _bumped = const [];
      _anim.duration = _Die.rollTime;
      widget.onMoving(true);
      _anim.forward(from: 0);
      return;
    }
    final steps = <int>[from];
    var at = from;
    for (var i = 0; i < die; i++) {
      // Up to 100, then back down for a bounce.
      final overshoot = from + i + 1 > SnakesLaddersGame.goal;
      at += overshoot ? -1 : 1;
      steps.add(at);
    }
    _mover = r['by'] as String?;
    _steps = steps;
    _jumpTo = via == null ? null : r['to'] as int;
    _jumpKind = via?['kind'] as String?;
    _bumped = ((r['bumped'] as List?) ?? const []).cast<String>();
    _bumpedFrom = r['to'] as int? ?? 0;
    _anim.duration = _moveEnd + (_bumped.isEmpty ? Duration.zero : _bump);
    widget.onMoving(true);
    _anim.forward(from: 0);
  }

  Duration get _jumpTime => switch (_jumpKind) {
        'ladder' => _climb,
        'snake' => _swallow,
        _ => Duration.zero,
      };

  /// When the mover's own journey is over (before anyone is bumped).
  Duration get _moveEnd =>
      _Die.rollTime + _hop * (_steps.length - 1) + _jumpTime;

  int get _ms =>
      ((_anim.duration ?? Duration.zero) * _anim.value).inMilliseconds;

  /// Milliseconds into the hops (negative while the die is rolling).
  int get _hopMs => _ms - _Die.rollTime.inMilliseconds;
  int get _hopsEnd => _hop.inMilliseconds * (_steps.length - 1);

  /// 0 to 1 through the ladder climb or the swallow, once it has begun.
  double? get _jumpT {
    if (_jumpKind == null) return null;
    final t = (_hopMs - _hopsEnd) / _jumpTime.inMilliseconds;
    return t < 0 ? null : t.clamp(0.0, 1.0);
  }

  /// 0 to 1 through the bump, once it has begun.
  double? get _bumpT {
    if (_bumped.isEmpty) return null;
    final t = (_ms - _moveEnd.inMilliseconds) / _bump.inMilliseconds;
    return t < 0 ? null : t.clamp(0.0, 1.0);
  }

  void _once(String key, VoidCallback play) {
    if (_sounded.add(key)) play();
  }

  void _onTick() {
    if (_mover == null || _hopMs < 0) return;
    final hop = _hopMs ~/ _hop.inMilliseconds + 1;
    if (hop <= _steps.length - 1) _once('hop$hop', () => Sfx.play(Sound.vote));
    final jt = _jumpT;
    if (jt != null) {
      if (_jumpKind == 'ladder') {
        _once('climb', () => Sfx.play(Sound.correct));
      } else {
        _once('gulp', () => Sfx.play(Sound.wrong));
        if (jt > 0.86) _once('out', () => Sfx.play(Sound.pop));
      }
    }
    if (_bumpT != null) {
      _once('bump', () {
        Sfx.play(Sound.burst);
        Sfx.buzz(80);
      });
    }
  }

  void _finish() {
    final move = _shownMove;
    setState(() {
      _mover = null;
      _steps = const [];
      _bumped = const [];
      _jumpKind = null;
    });
    widget.onMoving(false);
    widget.onSettled(move);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  /// Where the moving token is right now, and how big.
  _Pose _moverPose(_Geometry g) {
    final ms = _hopMs;
    if (ms <= 0 || _steps.length < 2) {
      return (at: g.center(_steps.first), scale: 1.0);
    }
    final hopMs = _hop.inMilliseconds;
    if (ms < _hopsEnd) {
      final i = ms ~/ hopMs;
      final t = (ms % hopMs) / hopMs;
      final a = g.center(_steps[i]), b = g.center(_steps[i + 1]);
      final lift = sin(t * pi) * g.cell * 0.35;
      return (
        at: Offset.lerp(a, b, Curves.easeInOut.transform(t))! - Offset(0, lift),
        scale: 1.0,
      );
    }
    final end = g.center(_steps.last);
    final t = _jumpT;
    if (t == null || _jumpTo == null) return (at: end, scale: 1.0);
    if (_jumpKind == 'ladder') {
      return (
        at: Offset.lerp(
            end, g.center(_jumpTo!), Curves.easeInOut.transform(t))!,
        scale: 1.0 + 0.15 * sin(t * pi),
      );
    }
    // Swallowed: pulled into the open mouth, gone while it travels down the
    // body, then out at the tail.
    final snake = _SnakeShape(g, _steps.last, _jumpTo!);
    if (t < 0.25) {
      final s = Curves.easeIn.transform((t / 0.25).clamp(0.0, 1.0));
      return (at: Offset.lerp(end, snake.mouth, s)!, scale: 1 - 0.85 * s);
    }
    if (t < 0.86) return (at: snake.mouth, scale: 0);
    final s = Curves.easeOutBack.transform((t - 0.86) / 0.14);
    return (at: g.center(_jumpTo!), scale: 0.15 + 0.85 * s);
  }

  @override
  Widget build(BuildContext context) {
    final g = _Geometry(widget.size);
    final game = widget.game;
    final positions = game.positions;
    final tokenSize = g.cell * 0.56;

    return SizedBox(
      width: g.size,
      height: g.size + g.startStrip,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          // Tokens resting on the same square fan out a little.
          final resting = <int, List<String>>{};
          for (final id in game.playerIds) {
            if (id == _mover) continue;
            resting.putIfAbsent(positions[id] ?? 0, () => []).add(id);
          }
          final slots = <String, Offset>{};
          resting.forEach((square, ids) {
            final c = g.center(square);
            for (var i = 0; i < ids.length; i++) {
              final Offset spread;
              if (square == 0) {
                spread = Offset(i * tokenSize * 1.1, 0);
              } else if (ids.length == 1) {
                spread = Offset.zero;
              } else {
                final a = i / ids.length * 2 * pi;
                spread = Offset(cos(a), sin(a)) * g.cell * 0.2;
              }
              slots[ids[i]] = c + spread;
            }
          });
          final tokens = <(String, Offset, double)>[];
          final bt = _bumpT;
          for (final e in slots.entries) {
            var at = e.value;
            if (_bumped.contains(e.key)) {
              // Still on the square until the mover lands, then knocked
              // flying back to the start.
              final from = g.center(_bumpedFrom);
              if (bt == null) {
                at = from;
              } else {
                final t = Curves.easeInOut.transform(bt);
                at = Offset.lerp(from, e.value, t)! -
                    Offset(0, sin(t * pi) * g.cell * 1.2);
              }
            }
            tokens.add((e.key, at, 1.0));
          }
          _Pose? pose;
          if (_mover != null) {
            pose = _moverPose(g);
            tokens.add((_mover!, pose.at, pose.scale));
          }

          // The snake doing the swallowing is drawn again on top, mouth
          // open and with a lump sliding down its body.
          final jt = _jumpT;
          Widget? eating;
          if (_jumpKind == 'snake' && jt != null && _jumpTo != null) {
            final mouth = jt < 0.3
                ? Curves.easeOut.transform((jt / 0.12).clamp(0.0, 1.0))
                : 1 - ((jt - 0.3) / 0.15).clamp(0.0, 1.0);
            final lump = jt < 0.25 || jt > 0.9 ? null : (jt - 0.25) / 0.62;
            eating = Positioned.fill(
              child: CustomPaint(
                painter: _EatingPainter(
                  g: g,
                  head: _steps.last,
                  tail: _jumpTo!,
                  mouth: mouth,
                  lump: lump,
                  lumpColor: playerColor(_mover ?? ''),
                ),
              ),
            );
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _BoardPainter(g)),
                ),
              ),
              if (eating != null) eating,
              Positioned(
                left: 0,
                top: g.size,
                width: g.size,
                height: g.startStrip,
                child: Padding(
                  padding: EdgeInsets.only(left: g.cell * 0.1),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('START',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant)),
                  ),
                ),
              ),
              for (final (id, at, scale) in tokens)
                if (scale > 0.01)
                  Positioned(
                    key: ValueKey('token-$id'),
                    left: at.dx - tokenSize / 2,
                    top: at.dy - tokenSize / 2,
                    child: Transform.scale(
                      scale: scale,
                      child: _Token(
                        id: id,
                        name: game.nameOf(id),
                        size: tokenSize,
                        active: id == game.turn,
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _Token extends StatelessWidget {
  const _Token({
    required this.id,
    required this.name,
    required this.size,
    required this.active,
  });

  final String id;
  final String name;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = playerColor(id);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: [Color.lerp(color, Colors.white, 0.35)!, color],
        ),
        border: Border.all(color: Colors.white, width: max(1.5, size * 0.08)),
        boxShadow: [
          BoxShadow(
            color: active
                ? color.withValues(alpha: 0.8)
                : Colors.black.withValues(alpha: 0.35),
            blurRadius: active ? 10 : 4,
            spreadRadius: active ? 2 : 0,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.48,
          height: 1,
        ),
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.g);

  final _Geometry g;

  static const _tiles = [
    Color(0xFFFDE68A),
    Color(0xFFFBCFE8),
    Color(0xFFBFDBFE),
    Color(0xFFBBF7D0),
    Color(0xFFDDD6FE),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final cell = g.cell;
    final board = Rect.fromLTWH(0, 0, g.size, g.size);
    canvas.save();
    canvas
        .clipRRect(RRect.fromRectAndRadius(board, Radius.circular(cell * 0.3)));

    // Squares and their numbers.
    for (var n = 1; n <= 100; n++) {
      final c = g.center(n);
      final rect = Rect.fromCenter(center: c, width: cell, height: cell);
      final i = n - 1;
      final color = n == 100
          ? const Color(0xFFFFC93C)
          : _tiles[(i ~/ 10 + i % 10) % _tiles.length];
      canvas.drawRect(rect, Paint()..color = color);
      _text(
        canvas,
        n == 100 ? '100 ✨' : '$n',
        rect.topLeft + Offset(cell * 0.08, cell * 0.05),
        cell * (n == 100 ? 0.2 : 0.22),
        const Color(0xFF3B2A63).withValues(alpha: 0.7),
      );
    }
    canvas.restore();

    SnakesLaddersGame.ladders.forEach((foot, l) => _ladder(canvas, foot, l.to));
    SnakesLaddersGame.snakes
        .forEach((head, s) => _SnakeShape(g, head, s.to).paint(canvas));
  }

  void _ladder(Canvas canvas, int foot, int top) {
    final a = g.center(foot), b = g.center(top);
    final d = b - a;
    final len = d.distance;
    final dir = d / len;
    final normal = Offset(-dir.dy, dir.dx) * g.cell * 0.17;
    final rail = Paint()
      ..color = const Color(0xFF92400E)
      ..strokeWidth = g.cell * 0.075
      ..strokeCap = StrokeCap.round;
    final rung = Paint()
      ..color = const Color(0xFFD97706)
      ..strokeWidth = g.cell * 0.06
      ..strokeCap = StrokeCap.round;
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.18)
      ..strokeWidth = g.cell * 0.1
      ..strokeCap = StrokeCap.round;
    final lift = Offset(g.cell * 0.04, g.cell * 0.05);
    canvas.drawLine(a + normal + lift, b + normal + lift, shadow);
    canvas.drawLine(a - normal + lift, b - normal + lift, shadow);
    final rungs = max(2, (len / (g.cell * 0.38)).floor());
    for (var i = 1; i < rungs; i++) {
      final p = a + d * (i / rungs);
      canvas.drawLine(p + normal, p - normal, rung);
    }
    canvas.drawLine(a + normal, b + normal, rail);
    canvas.drawLine(a - normal, b - normal, rail);
  }

  void _text(Canvas canvas, String s, Offset at, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
            fontSize: size, color: color, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_BoardPainter old) => old.g.size != g.size;
}

/// The one snake that is swallowing a token, drawn over the board.
class _EatingPainter extends CustomPainter {
  _EatingPainter({
    required this.g,
    required this.head,
    required this.tail,
    required this.mouth,
    required this.lump,
    required this.lumpColor,
  });

  final _Geometry g;
  final int head;
  final int tail;
  final double mouth;
  final double? lump;
  final Color lumpColor;

  @override
  void paint(Canvas canvas, Size size) {
    _SnakeShape(g, head, tail)
        .paint(canvas, mouth: mouth, lump: lump, lumpColor: lumpColor);
  }

  @override
  bool shouldRepaint(_EatingPainter old) =>
      old.mouth != mouth || old.lump != lump || old.g.size != g.size;
}

/// A snake from [head] to [tail]: a smooth, tapering body with a patterned
/// back and a pale belly, and a head with slit-eyed eyes and a forked
/// tongue. It can open its mouth and carry a lump (a swallowed token).
class _SnakeShape {
  _SnakeShape(this.g, this.head, this.tail) {
    final a = g.center(head), b = g.center(tail);
    final d = b - a;
    final len = d.distance;
    final dir = d / len;
    final normal = Offset(-dir.dy, dir.dx);
    // Gentle S-bends along the line from head to tail; straighter at both
    // ends so the head points the right way and the tail tucks in.
    final waves = max(1, (len / (g.cell * 2.1)).round());
    final amp = g.cell * 0.36;
    for (var i = 0; i <= _samples; i++) {
      final t = i / _samples;
      final envelope = pow(sin(t * pi), 0.7).toDouble();
      spine.add(a +
          d * t +
          normal * (sin(t * waves * 2 * pi + 0.4) * amp * envelope));
    }
    final f = spine[0] - spine[3];
    forward = f / f.distance;
    final i = SnakesLaddersGame.snakes.keys.toList().indexOf(head);
    colors = _palettes[max(0, i) % _palettes.length];
  }

  final _Geometry g;
  final int head;
  final int tail;
  static const _samples = 60;
  final spine = <Offset>[];
  late final Offset forward;
  late final ({Color base, Color pattern, Color belly}) colors;

  static const _palettes = [
    (
      base: Color(0xFF2F9E44),
      pattern: Color(0xFF14532D),
      belly: Color(0xFFD9F99D)
    ),
    (
      base: Color(0xFFD97706),
      pattern: Color(0xFF7C2D12),
      belly: Color(0xFFFDE68A)
    ),
    (
      base: Color(0xFF7C3AED),
      pattern: Color(0xFF3B0764),
      belly: Color(0xFFE9D5FF)
    ),
    (
      base: Color(0xFF0F9F9A),
      pattern: Color(0xFF134E4A),
      belly: Color(0xFFCCFBF1)
    ),
    (
      base: Color(0xFFE11D48),
      pattern: Color(0xFF4C0519),
      belly: Color(0xFFFFE4E6)
    ),
  ];

  double get _headLength => g.cell * 0.5;
  double get _headWidth => g.cell * 0.4;

  /// Where a swallowed token disappears: just inside the jaws.
  Offset get mouth => spine[0] + forward * (_headLength * 0.35);

  /// Body width at [t] (0 head, 1 tail): a slim neck, a full middle, a
  /// long taper to a point.
  double _width(double t, double? lump) {
    final full = g.cell * 0.3;
    double w;
    if (t < 0.08) {
      w = full * (0.72 + 0.28 * (t / 0.08));
    } else if (t < 0.5) {
      w = full;
    } else {
      final k = (t - 0.5) / 0.5;
      w = full * (1 - 0.94 * pow(k, 1.4));
    }
    if (lump != null) {
      final x = (t - lump) / 0.06;
      w *= 1 + 0.85 * exp(-x * x);
    }
    return w;
  }

  Offset _normalAt(int i) {
    final a = spine[max(0, i - 1)], b = spine[min(_samples, i + 1)];
    final d = b - a;
    final n = Offset(-d.dy, d.dx);
    return n / n.distance;
  }

  void paint(
    Canvas canvas, {
    double mouth = 0,
    double? lump,
    Color? lumpColor,
  }) {
    final cell = g.cell;
    final left = <Offset>[], right = <Offset>[], widths = <double>[];
    for (var i = 0; i <= _samples; i++) {
      final w = _width(i / _samples, lump);
      final n = _normalAt(i);
      widths.add(w);
      left.add(spine[i] + n * (w / 2));
      right.add(spine[i] - n * (w / 2));
    }
    final body = Path()..moveTo(left.first.dx, left.first.dy);
    for (final p in left.skip(1)) {
      body.lineTo(p.dx, p.dy);
    }
    for (final p in right.reversed) {
      body.lineTo(p.dx, p.dy);
    }
    body.close();

    // Shadow, body, belly, markings, shine, outline.
    canvas.drawPath(
      body.shift(Offset(cell * 0.05, cell * 0.06)),
      Paint()..color = Colors.black.withValues(alpha: 0.2),
    );
    canvas.drawPath(body, Paint()..color = colors.base);
    for (var i = 0; i < _samples; i++) {
      final n = _normalAt(i);
      final w = widths[i];
      canvas.drawLine(
        spine[i] - n * (w * 0.26),
        spine[i + 1] - _normalAt(i + 1) * (widths[i + 1] * 0.26),
        Paint()
          ..color = colors.belly.withValues(alpha: 0.85)
          ..strokeWidth = w * 0.3
          ..strokeCap = StrokeCap.round,
      );
    }
    // Diamond markings down the back.
    for (var i = 4; i < _samples - 4; i += 3) {
      final c = spine[i];
      final along = spine[i + 1] - spine[i - 1];
      final u = along / along.distance;
      final n = Offset(-u.dy, u.dx);
      final w = widths[i];
      final s = w * 0.5;
      final shift = n * (w * 0.08);
      canvas.drawPath(
        Path()
          ..moveTo((c + u * s * 0.75 + shift).dx, (c + u * s * 0.75 + shift).dy)
          ..lineTo((c + n * s * 0.42 + shift).dx, (c + n * s * 0.42 + shift).dy)
          ..lineTo((c - u * s * 0.75 + shift).dx, (c - u * s * 0.75 + shift).dy)
          ..lineTo((c - n * s * 0.42 + shift).dx, (c - n * s * 0.42 + shift).dy)
          ..close(),
        Paint()..color = colors.pattern.withValues(alpha: 0.75),
      );
    }
    if (lump != null && lumpColor != null) {
      // The swallowed token, faintly visible through the skin.
      final i = (lump * _samples).round().clamp(0, _samples);
      canvas.drawCircle(spine[i], widths[i] * 0.32,
          Paint()..color = lumpColor.withValues(alpha: 0.55));
    }
    for (var i = 0; i < _samples; i++) {
      canvas.drawLine(
        spine[i] + _normalAt(i) * (widths[i] * 0.22),
        spine[i + 1] + _normalAt(i + 1) * (widths[i + 1] * 0.22),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.28)
          ..strokeWidth = widths[i] * 0.1
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1.0, cell * 0.018)
        ..color = colors.pattern.withValues(alpha: 0.9),
    );
    _paintHead(canvas, mouth);
  }

  void _paintHead(Canvas canvas, double open) {
    final len = _headLength, wid = _headWidth;
    canvas.save();
    canvas.translate(spine[0].dx, spine[0].dy);
    canvas.rotate(atan2(forward.dy, forward.dx));
    // The head swells as the jaws open wide to eat.
    canvas.scale(1 + 0.5 * open);
    // Local space: +x points out of the mouth.
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.0, g.cell * 0.018)
      ..color = colors.pattern;

    // Forked tongue, flicking out while the mouth is shut.
    if (open < 0.05) {
      final tongue = Paint()
        ..color = const Color(0xFFE11D48)
        ..strokeWidth = g.cell * 0.025
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final tip = len * 0.85;
      canvas.drawPath(
        Path()
          ..moveTo(len * 0.5, 0)
          ..lineTo(tip, 0)
          ..moveTo(tip, 0)
          ..lineTo(tip + len * 0.14, -wid * 0.12)
          ..moveTo(tip, 0)
          ..lineTo(tip + len * 0.14, wid * 0.12),
        tongue,
      );
    }

    // The head: wide at the jaw hinge, narrowing to a rounded snout. With
    // the mouth open, it splits into an upper and a lower jaw.
    Path jaw(double sign) => Path()
      ..moveTo(-len * 0.32, 0)
      ..cubicTo(-len * 0.32, sign * wid * 0.62, len * 0.18, sign * wid * 0.62,
          len * 0.5, sign * wid * 0.12)
      ..quadraticBezierTo(len * 0.56, 0, len * 0.5, 0)
      ..close();
    final angle = open * 0.8;
    final skin = Paint()..color = colors.base;
    if (open > 0.02) {
      // Inside of the mouth, then two fangs.
      canvas.drawPath(
        Path()
          ..moveTo(-len * 0.1, 0)
          ..lineTo(len * 0.55 * cos(angle), -len * 0.55 * sin(angle))
          ..lineTo(len * 0.55 * cos(angle), len * 0.55 * sin(angle))
          ..close(),
        Paint()..color = const Color(0xFF7F1D1D),
      );
    }
    for (final sign in [-1.0, 1.0]) {
      canvas.save();
      canvas.rotate(sign * angle);
      final p = jaw(sign);
      canvas.drawPath(p, skin);
      canvas.drawPath(p, outline);
      if (open > 0.02) {
        canvas.drawPath(
          Path()
            ..moveTo(len * 0.36, sign * wid * 0.08)
            ..lineTo(len * 0.42, sign * wid * 0.08)
            ..lineTo(len * 0.39, -sign * wid * 0.08 * open)
            ..close(),
          Paint()..color = Colors.white,
        );
      }
      canvas.restore();
    }
    // A darker cap on top of the head.
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(-len * 0.05, 0),
          width: len * 0.42,
          height: wid * 0.32),
      Paint()..color = colors.pattern.withValues(alpha: 0.55),
    );

    // Eyes: yellow with a slit pupil, set back on either side.
    for (final sign in [-1.0, 1.0]) {
      canvas.save();
      canvas.rotate(sign * angle);
      final eye = Offset(len * 0.08, sign * wid * 0.3);
      canvas.drawCircle(eye, g.cell * 0.065, Paint()..color = colors.pattern);
      canvas.drawCircle(
          eye, g.cell * 0.05, Paint()..color = const Color(0xFFFDE047));
      canvas.drawOval(
        Rect.fromCenter(
            center: eye, width: g.cell * 0.05, height: g.cell * 0.018),
        Paint()..color = Colors.black,
      );
      // Nostril.
      canvas.drawCircle(Offset(len * 0.44, sign * wid * 0.07), g.cell * 0.012,
          Paint()..color = colors.pattern);
      canvas.restore();
    }
    canvas.restore();
  }
}

// ---------------------------------------------------------------------------
// Done
// ---------------------------------------------------------------------------

class _DonePage extends StatelessWidget {
  const _DonePage(this.game);

  final _Snl game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final winner = game.winner ?? '';
    final iWon = winner == game.me;
    final positions = game.positions;
    final ranked = [...game.playerIds]
      ..sort((a, b) => (positions[b] ?? 0) - (positions[a] ?? 0));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PlayOnce(sound: Sound.victory, buzz: true),
        const SizedBox(height: 12),
        PopIn(
          child: Column(
            children: [
              PlayerAvatar(id: winner, name: game.nameOf(winner), size: 88),
              const SizedBox(height: 10),
              Text(
                iWon
                    ? 'You reached moksha!'
                    : '${game.nameOf(winner)} reached moksha!',
                textAlign: TextAlign.center,
                style: Brand.display(theme.textTheme.headlineMedium, 800),
              ),
              const SizedBox(height: 4),
              Text(
                'Square 100: liberation, and the win.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final (i, id) in ranked.indexed)
                  ListTile(
                    leading: PlayerAvatar(id: id, name: game.nameOf(id)),
                    title: Text(
                        '${i + 1}. ${game.youOr(id)}'
                        '${id == winner ? '  🏆' : ''}',
                        style: theme.textTheme.titleSmall),
                    subtitle: Text(() {
                      final s = game.statsOf(id);
                      final l = s['ladders'] ?? 0, n = s['snakes'] ?? 0;
                      return '$l ${l == 1 ? 'ladder' : 'ladders'} climbed · '
                          '$n ${n == 1 ? 'snake' : 'snakes'} · '
                          '${s['rolls'] ?? 0} rolls';
                    }()),
                    trailing: Text(
                      'Square ${positions[id] ?? 0}',
                      style: Brand.display(theme.textTheme.titleSmall, 700),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (game.wins.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Wins so far: ${[
              for (final id in game.playerIds)
                if ((game.wins[id] ?? 0) > 0)
                  '${game.youOr(id)} ${game.wins[id]}',
            ].join(' · ')}',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => game.send({'type': 'start'}),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          icon: const Icon(Icons.replay_rounded),
          label: const Text('Play again'),
        ),
        const SizedBox(height: 20),
        const _OriginCard(),
      ],
    );
  }
}
