import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../audio/sfx.dart';
import '../net/game_client.dart';
import '../theme/brand.dart';
import 'partner_lobby.dart';

const _tigerEmoji = '🐯';
const _goatEmoji = '🐐';
const _tigerColor = Color(0xFFF59E0B);
const _goatColor = Color(0xFFF1F5F9);

/// Bagh-Chal: lobby → playing → done (→ playing on a rematch).
class BaghChalView extends StatefulWidget {
  const BaghChalView({super.key, required this.client});

  final GameClient client;

  @override
  State<BaghChalView> createState() => _BaghChalViewState();
}

class _BaghChalViewState extends State<BaghChalView> {
  late String _phase = _Bagh(widget.client).phase;
  late int _moves = _Bagh(widget.client).moves;

  @override
  void didUpdateWidget(BaghChalView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _playSounds(_Bagh(widget.client));
  }

  /// One sound per change: a new game, a move, a capture, the end.
  void _playSounds(_Bagh game) {
    final phase = game.phase;
    final moves = game.moves;
    if (phase != _phase) {
      if (phase == 'playing') Sfx.play(Sound.turnStart);
      if (phase == 'done') {
        Sfx.play(game.iWon
            ? Sound.victory
            : game.winner == 'draw'
                ? Sound.reveal
                : Sound.wrong);
      }
    } else if (phase == 'playing' && moves != _moves) {
      // Your own moves already made their sound when you tapped.
      final last = game.lastMove;
      if (last != null && last['by'] != game.mySide) {
        Sfx.play(last['over'] != null ? Sound.wrong : Sound.vote);
      }
    }
    _phase = phase;
    _moves = moves;
  }

  @override
  Widget build(BuildContext context) {
    final game = _Bagh(widget.client);
    final Widget page = switch (game.phase) {
      'playing' => _PlayingPage(game),
      'done' => _DonePage(game),
      _ => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PartnerLobby(
              client: widget.client,
              title: 'Bagh-Chal',
              description: 'Four tigers hunt, twenty goats try to trap them. '
                  'You swap sides every game.',
            ),
            const SizedBox(height: 20),
            const _OriginCard(),
            const SizedBox(height: 12),
            const _RulesCard(),
          ],
        ),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: KeyedSubtree(
            key: ValueKey('${game.phase}-${game.gameNumber}'),
            child: page,
          ),
        ),
      ),
    );
  }
}

/// Typed reads over the raw state map.
class _Bagh {
  _Bagh(this.client);

  final GameClient client;

  Map<String, Object?> get _s => client.state;
  String get phase => _s['phase'] as String? ?? 'lobby';
  int get gameNumber => _s['game'] as int? ?? 0;
  List<String> get board => BaghChalGame.boardOf(_s);
  String get turn => _s['turn'] as String? ?? BaghChalGame.goat;
  int get placed => _s['placed'] as int? ?? 0;
  int get captured => _s['captured'] as int? ?? 0;
  int get moves => _s['moves'] as int? ?? 0;
  int get goatsToWin => _s['goatsToWin'] as int? ?? 5;
  int get goatsLeftToPlace => BaghChalGame.totalGoats - placed;
  bool get placing => placed < BaghChalGame.totalGoats;
  String? get winner => _s['winner'] as String?;
  String? get reason => _s['reason'] as String?;

  Map<String, Object?>? get lastMove {
    final m = _s['lastMove'];
    return m is Map ? Map<String, Object?>.from(m) : null;
  }

  String get me => client.playerId ?? '';
  String get mySide =>
      _s['tigers'] == me ? BaghChalGame.tiger : BaghChalGame.goat;
  bool get myTurn => phase == 'playing' && turn == mySide;
  bool get iWon => winner == mySide;

  String get partnerName => partnerOf(client)?.name ?? 'Your partner';
  String? get partnerId => partnerOf(client)?.id;

  int winsOf(String? id) {
    final wins = _s['wins'];
    if (id == null || wins is! Map) return 0;
    return wins[id] as int? ?? 0;
  }

  void send(Map<String, Object?> action) => client.sendAction(action);
}

String _sideName(String side) =>
    side == BaghChalGame.tiger ? 'Tigers' : 'Goats';

String _sideEmoji(String side) =>
    side == BaghChalGame.tiger ? _tigerEmoji : _goatEmoji;

// ---------------------------------------------------------------------------
// Playing
// ---------------------------------------------------------------------------

class _PlayingPage extends StatelessWidget {
  const _PlayingPage(this.game);

  final _Bagh game;

  Future<void> _confirmResign(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Resign this game?'),
        content: Text('${game.partnerName} wins this one.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep playing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Resign'),
          ),
        ],
      ),
    );
    if (yes == true) game.send({'type': 'resign'});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final side = game.mySide;
    final String prompt;
    if (!game.myTurn) {
      prompt = '${game.partnerName} is thinking…';
    } else if (side == BaghChalGame.goat && game.placing) {
      prompt = 'Your turn: place a goat on any empty point';
    } else if (side == BaghChalGame.goat) {
      prompt = 'Your turn: move a goat one step';
    } else {
      prompt = 'Your turn: move a tiger, or jump a goat to capture it';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(_sideEmoji(side), style: const TextStyle(fontSize: 28)),
            const SizedBox(width: 8),
            Expanded(
              child: Text('You are the ${_sideName(side)}',
                  style: Brand.display(theme.textTheme.titleLarge, 700)),
            ),
            IconButton(
              tooltip: 'How to play',
              icon: const Icon(Icons.help_outline_rounded),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => const SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: _Rules(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _ScoreStrip(game),
        const SizedBox(height: 12),
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: game.myTurn
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(prompt,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                  color: game.myTurn
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onSurfaceVariant)),
        ),
        const SizedBox(height: 16),
        _FitBoard(
            child: _Board(
          board: game.board,
          lastMove: game.lastMove,
          moveNumber: game.moves,
          mySide: side,
          interactive: game.myTurn,
          placing: side == BaghChalGame.goat && game.placing,
          onPlace: (to) => game.send({'type': 'place', 'to': to}),
          onMove: (from, to) =>
              game.send({'type': 'move', 'from': from, 'to': to}),
        )),
        const SizedBox(height: 16),
        Align(
          child: TextButton.icon(
            onPressed: () => _confirmResign(context),
            icon: const Icon(Icons.flag_outlined),
            label: const Text('Resign'),
          ),
        ),
      ],
    );
  }
}

/// Goats still to place, and captures out of the five the tigers need.
class _ScoreStrip extends StatelessWidget {
  const _ScoreStrip(this.game);

  final _Bagh game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget stat(String emoji, String label, String value) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Text(emoji, style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(value,
                          style:
                              Brand.display(theme.textTheme.titleMedium, 700)),
                      Text(label,
                          style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    return Row(
      children: [
        stat(_goatEmoji, 'goats to place', '${game.goatsLeftToPlace}'),
        const SizedBox(width: 10),
        stat(_tigerEmoji, 'goats captured',
            '${game.captured} / ${game.goatsToWin}'),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// The board
// ---------------------------------------------------------------------------

/// The 5×5 board. Tap a piece to see where it can go, then tap a spot.
/// Goats still being placed tap any empty point.
class _Board extends StatefulWidget {
  const _Board({
    required this.board,
    required this.lastMove,
    required this.moveNumber,
    required this.mySide,
    required this.interactive,
    required this.placing,
    this.onPlace,
    this.onMove,
  });

  final List<String> board;
  final Map<String, Object?>? lastMove;
  final int moveNumber;
  final String mySide;
  final bool interactive;
  final bool placing;
  final ValueChanged<int>? onPlace;
  final void Function(int from, int to)? onMove;

  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  int? _selected;

  // Dragging: the piece picked up, and how far it has been moved.
  int? _dragFrom;
  Offset _dragDelta = Offset.zero;
  double _dragDistance = 0;
  bool _wasSelected = false;

  /// A move dropped and sent, shown in place until the host confirms it.
  ({int from, int to})? _pending;

  /// The move number whose slide animation to skip: the piece was dragged
  /// there by hand, so it should not slide again.
  int? _noSlideFor;

  // Board geometry from the last layout, for turning drag positions into
  // points.
  double _margin = 0;
  double _gap = 1;

  @override
  void didUpdateWidget(_Board oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.moveNumber != oldWidget.moveNumber) {
      if (_pending != null) _noSlideFor = widget.moveNumber;
      _pending = null;
      _selected = null;
    }
    if (!widget.interactive) {
      _selected = null;
      _dragFrom = null;
    }
  }

  Offset _at(int i) => Offset(
        _margin + (i % BaghChalGame.size) * _gap,
        _margin + (i ~/ BaghChalGame.size) * _gap,
      );

  /// The point under [p], if it is close enough to one.
  int? _nearest(Offset p) {
    final col = ((p.dx - _margin) / _gap).round();
    final row = ((p.dy - _margin) / _gap).round();
    if (col < 0 || col >= BaghChalGame.size) return null;
    if (row < 0 || row >= BaghChalGame.size) return null;
    final i = row * BaghChalGame.size + col;
    return (_at(i) - p).distance <= _gap * 0.5 ? i : null;
  }

  void _dragStart(int point) {
    if (!widget.interactive) return;
    setState(() {
      _wasSelected = _selected == point;
      _dragFrom = point;
      _selected = point;
      _dragDelta = Offset.zero;
      _dragDistance = 0;
    });
  }

  void _dragUpdate(Offset delta) {
    if (_dragFrom == null) return;
    setState(() {
      _dragDelta += delta;
      _dragDistance += delta.distance;
    });
  }

  void _dragEnd() {
    final from = _dragFrom;
    if (from == null) return;
    final drop = _nearest(_at(from) + _dragDelta);
    final moved = _dragDistance;
    setState(() {
      _dragFrom = null;
      _dragDelta = Offset.zero;
    });
    // Barely moved: it was a tap, which picks the piece up or puts it down.
    if (moved < 6) {
      if (_wasSelected) setState(() => _selected = null);
      return;
    }
    final target = BaghChalGame.movesFrom(widget.board, from)
        .where((m) => m.to == drop)
        .firstOrNull;
    // Dropped somewhere it cannot go: it snaps back and stays selected.
    if (target == null) return;
    Sfx.play(target.over != null ? Sound.correct : Sound.pop);
    widget.onMove?.call(target.from, target.to);
    setState(() {
      _selected = null;
      _pending = (from: target.from, to: target.to);
    });
    // If the host turns the move down, put the piece back.
    final sentAt = widget.moveNumber;
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _pending != null && widget.moveNumber == sentAt) {
        setState(() => _pending = null);
      }
    });
  }

  void _dragCancel() {
    if (_dragFrom == null) return;
    setState(() {
      _dragFrom = null;
      _dragDelta = Offset.zero;
    });
  }

  List<BaghChalMove> get _targets => _selected == null
      ? const []
      : BaghChalGame.movesFrom(widget.board, _selected!);

  void _tap(int point) {
    if (!widget.interactive) return;
    final piece = widget.board[point];
    if (widget.placing) {
      if (piece == BaghChalGame.empty) {
        Sfx.play(Sound.pop);
        widget.onPlace?.call(point);
      }
      return;
    }
    final target = _targets.where((m) => m.to == point).firstOrNull;
    if (target != null) {
      Sfx.play(target.over != null ? Sound.correct : Sound.pop);
      widget.onMove?.call(target.from, target.to);
      setState(() => _selected = null);
      return;
    }
    if (piece == widget.mySide &&
        BaghChalGame.movesFrom(widget.board, point).isNotEmpty) {
      setState(() => _selected = point == _selected ? null : point);
    } else {
      setState(() => _selected = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, box) {
          final side = box.maxWidth;
          final margin = side * 0.09;
          final gap = (side - 2 * margin) / (BaghChalGame.size - 1);
          final pieceSize = gap * 0.7;
          _margin = margin;
          _gap = gap;
          final at = _at;
          final dragging = _dragFrom;
          final hovered =
              dragging == null ? null : _nearest(at(dragging) + _dragDelta);
          final pending = _pending;

          final last = widget.lastMove;
          final lastFrom = last?['from'] as int?;
          final lastTo = last?['to'] as int?;
          final slide = widget.moveNumber != _noSlideFor;
          final lastOver = last?['over'] as int?;
          final targets = {for (final m in _targets) m.to: m};
          final movable = widget.interactive && !widget.placing
              ? {
                  for (var i = 0; i < BaghChalGame.points; i++)
                    if (widget.board[i] == widget.mySide &&
                        BaghChalGame.movesFrom(widget.board, i).isNotEmpty)
                      i,
                }
              : const <int>{};

          Widget spot(int i, Widget child, {double? size, Key? key}) {
            final s = size ?? gap;
            final p = at(i);
            return Positioned(
              key: key,
              left: p.dx - s / 2,
              top: p.dy - s / 2,
              width: s,
              height: s,
              child: child,
            );
          }

          return RepaintBoundary(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF3B2F1E), Color(0xFF26301F)],
                ),
                border: Border.all(
                    color: const Color(0xFFB08D57).withValues(alpha: 0.5),
                    width: 2),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _LinesPainter(margin: margin, gap: gap),
                    ),
                  ),
                  // Where the last move came from.
                  if (lastFrom != null)
                    spot(
                        key: const ValueKey('last-from'),
                        lastFrom,
                        _Ring(
                            color: Colors.white.withValues(alpha: 0.35),
                            dashed: true),
                        size: pieceSize),
                  // A goat just captured, fading away.
                  if (lastOver != null)
                    spot(
                      key: const ValueKey('captured'),
                      lastOver,
                      TweenAnimationBuilder<double>(
                        key: ValueKey('over-${widget.moveNumber}'),
                        tween: Tween(begin: 1, end: 0),
                        duration: const Duration(milliseconds: 700),
                        builder: (context, v, child) => Opacity(
                          opacity: v,
                          child: Transform.scale(
                              scale: 1 + (1 - v) * 0.6, child: child),
                        ),
                        child: const _Piece(side: BaghChalGame.goat),
                      ),
                      size: pieceSize,
                    ),
                  for (var i = 0; i < BaghChalGame.points; i++)
                    if (widget.board[i] != BaghChalGame.empty && i != dragging)
                      spot(
                        key: ValueKey('piece-$i'),
                        // A dropped piece waits where it was put.
                        pending != null && i == pending.from ? pending.to : i,
                        _animated(
                          i == lastTo && slide
                              ? (lastFrom == null ? null : at(lastFrom) - at(i))
                              : Offset.zero,
                          isNew: i == lastTo && slide,
                          child: _Piece(
                            side: widget.board[i],
                            selected: i == _selected,
                            hint: movable.contains(i) && _selected == null,
                          ),
                        ),
                        size: pieceSize,
                      ),
                  // Where the selected piece can go. The one under a
                  // dragged piece grows, to show where it will land.
                  for (final m in targets.values)
                    spot(
                      key: ValueKey('target-${m.to}'),
                      m.to,
                      _Ring(
                        color: m.over != null
                            ? const Color(0xFFEF4444)
                            : theme.colorScheme.primary,
                        filled: true,
                      ),
                      size: pieceSize * (m.to == hovered ? 0.95 : 0.6),
                    ),
                  // The piece being dragged, under the finger, above the
                  // rest.
                  if (dragging != null)
                    spot(
                      key: const ValueKey('dragged'),
                      dragging,
                      Transform.translate(
                        offset: _dragDelta,
                        child: Transform.scale(
                          scale: 1.2,
                          child: _Piece(
                              side: widget.board[dragging], selected: true),
                        ),
                      ),
                      size: pieceSize,
                    ),
                  // Touch targets on every point, on top of everything. Your
                  // own pieces can be dragged, or tapped and then their
                  // destination tapped.
                  for (var i = 0; i < BaghChalGame.points; i++)
                    spot(
                      key: ValueKey('hit-$i'),
                      i,
                      Semantics(
                        button: true,
                        label: _describe(i),
                        onTap: () => _tap(i),
                        child: movable.contains(i)
                            ? RawGestureDetector(
                                behavior: HitTestBehavior.opaque,
                                gestures: {
                                  _GrabRecognizer:
                                      GestureRecognizerFactoryWithHandlers<
                                          _GrabRecognizer>(
                                    _GrabRecognizer.new,
                                    (r) {
                                      r.onStart = (_) => _dragStart(i);
                                      r.onUpdate = (d) => _dragUpdate(d.delta);
                                      r.onEnd = (_) => _dragEnd();
                                      r.onCancel = _dragCancel;
                                    },
                                  ),
                                },
                                child: MouseRegion(
                                  cursor: dragging == i
                                      ? SystemMouseCursors.grabbing
                                      : SystemMouseCursors.grab,
                                ),
                              )
                            : GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _tap(i),
                                child: MouseRegion(
                                  cursor: widget.interactive &&
                                          (widget.placing
                                              ? widget.board[i] ==
                                                  BaghChalGame.empty
                                              : movable.contains(i) ||
                                                  targets.containsKey(i))
                                      ? SystemMouseCursors.click
                                      : MouseCursor.defer,
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Slides a piece in from where it moved from, or pops in a new goat.
  Widget _animated(Offset? from, {required bool isNew, required Widget child}) {
    if (!isNew) return child;
    if (from == null) {
      return TweenAnimationBuilder<double>(
        key: ValueKey('place-${widget.moveNumber}'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutBack,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: child,
      );
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey('move-${widget.moveNumber}'),
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) =>
          Transform.translate(offset: from * v, child: child),
      child: child,
    );
  }

  String _describe(int i) {
    final row = i ~/ BaghChalGame.size + 1;
    final col = i % BaghChalGame.size + 1;
    final piece = switch (widget.board[i]) {
      BaghChalGame.tiger => 'tiger',
      BaghChalGame.goat => 'goat',
      _ => 'empty',
    };
    return 'Row $row, column $col: $piece';
  }
}

/// Keeps the whole board on screen on short, wide windows such as laptops,
/// leaving room for the header above it.
class _FitBoard extends StatelessWidget {
  const _FitBoard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: max(300, height - 340)),
        child: child,
      ),
    );
  }
}

/// A drag that claims the pointer as soon as it lands on a piece, so the
/// page does not scroll instead. A press without movement still ends with
/// onEnd, and the board treats that as a tap.
class _GrabRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _LinesPainter extends CustomPainter {
  _LinesPainter({required this.margin, required this.gap});

  final double margin;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0xFFD9B77E).withValues(alpha: 0.7)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    const n = BaghChalGame.size;
    Offset at(int r, int c) => Offset(margin + c * gap, margin + r * gap);

    for (var i = 0; i < n; i++) {
      canvas.drawLine(at(i, 0), at(i, n - 1), line);
      canvas.drawLine(at(0, i), at(n - 1, i), line);
    }
    // Diagonals run through every point whose row plus column is even.
    for (var r = 0; r < n - 1; r++) {
      for (var c = 0; c < n - 1; c++) {
        if ((r + c).isEven) {
          canvas.drawLine(at(r, c), at(r + 1, c + 1), line);
        } else {
          canvas.drawLine(at(r, c + 1), at(r + 1, c), line);
        }
      }
    }
    final dot = Paint()..color = const Color(0xFFD9B77E);
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        canvas.drawCircle(at(r, c), 4, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) =>
      old.margin != margin || old.gap != gap;
}

class _Piece extends StatelessWidget {
  const _Piece({required this.side, this.selected = false, this.hint = false});

  final String side;
  final bool selected;

  /// Can move this turn: a soft outline nudges a first-time player.
  final bool hint;

  @override
  Widget build(BuildContext context) {
    final isTiger = side == BaghChalGame.tiger;
    return AnimatedScale(
      scale: selected ? 1.15 : 1,
      duration: const Duration(milliseconds: 150),
      child: LayoutBuilder(
        builder: (context, box) => Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isTiger ? _tigerColor : _goatColor,
            border: Border.all(
              width: selected ? 3 : 2,
              color: selected
                  ? Colors.white
                  : hint
                      ? Colors.white.withValues(alpha: 0.7)
                      : Colors.black.withValues(alpha: 0.25),
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x66000000), offset: Offset(0, 3)),
            ],
          ),
          child: Text(
            isTiger ? _tigerEmoji : _goatEmoji,
            style: TextStyle(fontSize: box.maxWidth * 0.55, height: 1),
          ),
        ),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.color, this.filled = false, this.dashed = false});

  final Color color;
  final bool filled;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? color.withValues(alpha: 0.85) : null,
        border: filled
            ? Border.all(color: Colors.white, width: 2)
            : Border.all(color: color, width: dashed ? 2 : 3),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Done
// ---------------------------------------------------------------------------

class _DonePage extends StatelessWidget {
  const _DonePage(this.game);

  final _Bagh game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final winner = game.winner;
    final draw = winner == 'draw';
    final headline = draw
        ? "It's a draw"
        : game.iWon
            ? 'You win!'
            : '${game.partnerName} wins';
    final why = switch (game.reason) {
      'captured' => 'The tigers captured ${game.goatsToWin} goats.',
      'trapped' => winner == BaghChalGame.goat
          ? 'The goats trapped every tiger.'
          : 'The goats had no move left.',
      'resigned' =>
        '${winner == game.mySide ? game.partnerName : 'You'} resigned.',
      'repetition' => 'The same position came up three times.',
      'moves' => 'The game ran too long without a winner.',
      _ => '',
    };
    final nextSide = game.mySide == BaghChalGame.tiger
        ? BaghChalGame.goat
        : BaghChalGame.tiger;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          draw ? '🤝' : _sideEmoji(winner ?? BaghChalGame.goat),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 56),
        ),
        Text(headline,
            textAlign: TextAlign.center,
            style: Brand.display(theme.textTheme.headlineMedium, 700)),
        const SizedBox(height: 4),
        Text(why,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                _Tally(name: 'You', wins: game.winsOf(game.me)),
                Text('–', style: theme.textTheme.headlineSmall),
                _Tally(
                    name: game.partnerName, wins: game.winsOf(game.partnerId)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _FitBoard(
          child: _Board(
            board: game.board,
            lastMove: game.lastMove,
            moveNumber: game.moves,
            mySide: game.mySide,
            interactive: false,
            placing: false,
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: () => game.send({'type': 'start'}),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          icon: const Icon(Icons.replay_rounded),
          label: Text('Rematch: you play the ${_sideName(nextSide)} '
              '${_sideEmoji(nextSide)}'),
        ),
      ],
    );
  }
}

class _Tally extends StatelessWidget {
  const _Tally({required this.name, required this.wins});

  final String name;
  final int wins;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text('$wins',
              style: Brand.display(theme.textTheme.displaySmall, 700)),
          Text(name,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// About the game
// ---------------------------------------------------------------------------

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
                const Text('🇳🇵', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Text('From Nepal',
                    style: Brand.display(theme.textTheme.titleMedium, 700)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Bagh-Chal means "move the tigers" in Nepali. It has been '
              'played for centuries in Nepal, often scratched into stone or '
              'drawn in the dirt, with pebbles for pieces. It is a hunt '
              'where the two sides play completely differently: tigers are '
              'strong but few, goats are weak but many.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: _Rules(),
      ),
    );
  }
}

class _Rules extends StatelessWidget {
  const _Rules();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget rule(String emoji, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 30,
                  child: Text(emoji, style: const TextStyle(fontSize: 18))),
              Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('How to play',
            style: Brand.display(theme.textTheme.titleMedium, 700)),
        const SizedBox(height: 10),
        rule('🐯', 'Four tigers start on the corners. Goats move first.'),
        rule(
            '🐐',
            'Goats: place one goat per turn until all 20 are on '
                'the board. Then move one goat a step along a line.'),
        rule('➡️', 'Tigers: move one step along a line to an empty point.'),
        rule(
            '💥',
            'Tigers capture by jumping over a goat, in a straight '
                'line, to the empty point right behind it.'),
        rule(
            '🏆',
            'Tigers win by capturing 5 goats. Goats win by trapping '
                'every tiger so none can move.'),
        rule('🔁', 'The same position three times is a draw.'),
        const SizedBox(height: 4),
        Text(
          'Tip for goats: fill the edges and move in tight groups, so no '
          'goat ever has an empty point behind it.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
