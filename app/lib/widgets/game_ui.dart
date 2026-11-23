import 'dart:async';
import 'dart:math';
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../audio/sfx.dart';
import '../theme/brand.dart';
import 'player_avatar.dart';

// Pieces every game shares: pop-ins, the timer ring, leaderboards, the
// podium and the results screen.

/// Scales a child in with a little bounce the first time it is built,
/// after an optional [delay].
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child, this.delay = Duration.zero});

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

/// Time left until [endsAt], in whole seconds (never negative).
int secondsLeft(DateTime? endsAt, Duration total) {
  final left = endsAt == null ? total : endsAt.difference(DateTime.now());
  return max(0, (left.inMilliseconds / 1000).ceil());
}

/// The fraction of [total] left until [endsAt], 0 to 1.
double fractionLeft(DateTime? endsAt, Duration total) {
  if (total.inMilliseconds == 0) return 0;
  final left = endsAt == null ? total : endsAt.difference(DateTime.now());
  return (left.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

/// The colour of time running out: mint, then sun, then coral.
Color timeColor(double fraction) {
  if (fraction > 0.5) {
    return Color.lerp(Brand.sun, Brand.mint, (fraction - 0.5) * 2)!;
  }
  if (fraction > 0.2) {
    return Color.lerp(Brand.coral, Brand.sun, (fraction - 0.2) / 0.3)!;
  }
  return Brand.coral;
}

/// A ring that drains around [child] as a timer runs out, starting at the
/// top and going clockwise. It turns from mint to sun to coral, pulses in
/// the last ten seconds, and (with [ticks]) blips each of the last five.
/// It repaints on its own, without rebuilding [child].
class TimerRing extends StatefulWidget {
  const TimerRing({
    super.key,
    required this.endsAt,
    required this.total,
    required this.child,
    this.radius = 22,
    this.thickness = 6,
    this.ticks = true,
  });

  final DateTime? endsAt;
  final Duration total;
  final Widget child;
  final double radius;
  final double thickness;
  final bool ticks;

  @override
  State<TimerRing> createState() => _TimerRingState();
}

class _TimerRingState extends State<TimerRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _frames = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat();
  int? _lastSecond;

  @override
  void initState() {
    super.initState();
    _frames.addListener(_maybeTick);
  }

  void _maybeTick() {
    if (!widget.ticks || widget.endsAt == null) return;
    final s = secondsLeft(widget.endsAt, widget.total);
    if (s != _lastSecond) {
      if (_lastSecond != null && s > 0 && s <= 5) Sfx.play(Sound.tick);
      _lastSecond = s;
    }
  }

  @override
  void dispose() {
    _frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1);
    // The ring repaints every frame; keep that from redrawing the child or
    // anything around it.
    return RepaintBoundary(
        child: CustomPaint(
      foregroundPainter: _RingPainter(
        repaint: _frames,
        endsAt: widget.endsAt,
        total: widget.total,
        radius: widget.radius,
        thickness: widget.thickness,
        track: track,
      ),
      child: Padding(
        padding: EdgeInsets.all(widget.thickness + 3),
        child: RepaintBoundary(child: widget.child),
      ),
    ));
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required Listenable repaint,
    required this.endsAt,
    required this.total,
    required this.radius,
    required this.thickness,
    required this.track,
  }) : super(repaint: repaint);

  final DateTime? endsAt;
  final Duration total;
  final double radius;
  final double thickness;
  final Color track;

  /// A rounded rectangle traced clockwise from the middle of the top edge.
  static Path _outline(Rect r, double radius) {
    final rad = min(radius, min(r.width, r.height) / 2);
    return Path()
      ..moveTo(r.center.dx, r.top)
      ..lineTo(r.right - rad, r.top)
      ..arcToPoint(Offset(r.right, r.top + rad), radius: Radius.circular(rad))
      ..lineTo(r.right, r.bottom - rad)
      ..arcToPoint(Offset(r.right - rad, r.bottom),
          radius: Radius.circular(rad))
      ..lineTo(r.left + rad, r.bottom)
      ..arcToPoint(Offset(r.left, r.bottom - rad), radius: Radius.circular(rad))
      ..lineTo(r.left, r.top + rad)
      ..arcToPoint(Offset(r.left + rad, r.top), radius: Radius.circular(rad))
      ..lineTo(r.center.dx, r.top);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(thickness / 2);
    final path = _outline(rect, radius);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..color = track,
    );
    final f = fractionLeft(endsAt, total);
    if (f <= 0) return;

    final left = endsAt == null ? total : endsAt!.difference(DateTime.now());
    final urgent = left.inMilliseconds <= 10000;
    // In the last ten seconds, each second starts with a swell.
    final pulse = urgent ? 1 - (left.inMilliseconds % 1000) / 1000.0 : 0.0;
    final width = thickness * (1 + 0.5 * pulse);
    final color = timeColor(f);

    final PathMetric metric = path.computeMetrics().first;
    final remaining = metric.extractPath(0, metric.length * f);
    canvas.drawPath(
      remaining,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width + 6
        ..color = color.withValues(alpha: 0.25 + 0.25 * pulse)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(
      remaining,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.endsAt != endsAt || old.total != total || old.track != track;
}

/// "1:23" next to a small ring: the time left, for headers. With [ticks],
/// it blips each of the last [tickFrom] seconds and sounds the buzzer at 0.
class CountdownText extends StatefulWidget {
  const CountdownText({
    super.key,
    required this.endsAt,
    required this.total,
    this.ticks = false,
    this.tickFrom = 10,
  });

  final DateTime? endsAt;
  final Duration total;
  final bool ticks;
  final int tickFrom;

  @override
  State<CountdownText> createState() => _CountdownTextState();
}

class _CountdownTextState extends State<CountdownText> {
  late final Timer _ticker;
  int? _lastSecond;

  @override
  void initState() {
    super.initState();
    _lastSecond = secondsLeft(widget.endsAt, widget.total);
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      _maybeTick();
      setState(() {});
    });
  }

  void _maybeTick() {
    final s = secondsLeft(widget.endsAt, widget.total);
    if (s == _lastSecond) return;
    final counting = _lastSecond != null && s < _lastSecond!;
    _lastSecond = s;
    if (!widget.ticks || widget.endsAt == null || !counting) return;
    if (s == 0) {
      Sfx.play(Sound.timeUp);
    } else if (s <= widget.tickFrom) {
      Sfx.play(Sound.tick);
    }
  }

  @override
  void didUpdateWidget(CountdownText old) {
    super.didUpdateWidget(old);
    // A new timer: start counting from it, without a stray tick.
    if (old.endsAt != widget.endsAt) {
      _lastSecond = secondsLeft(widget.endsAt, widget.total);
    }
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = secondsLeft(widget.endsAt, widget.total);
    final color = timeColor(fractionLeft(widget.endsAt, widget.total));
    final text = Text(
      '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
      style: Brand.display(theme.textTheme.titleMedium, 700)?.copyWith(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.timer_outlined, size: 18, color: color),
        const SizedBox(width: 4),
        text,
      ],
    );
    // Ticks four times a second: its own layer, so the page stays put.
    if (s > 10 || s == 0) return RepaintBoundary(child: row);
    return RepaintBoundary(
        child: TweenAnimationBuilder<double>(
      key: ValueKey(s),
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
      builder: (context, v, child) => Transform.translate(
        offset: Offset(sin(v * pi * 6) * 3 * v, 0),
        child: Transform.scale(scale: 1 + 0.3 * v, child: child),
      ),
      child: row,
    ));
  }
}

// ---------------------------------------------------------------------------
// Scores
// ---------------------------------------------------------------------------

/// [order] sorted by score, highest first (ties keep join order).
List<String> rankByScore(Map<String, int> scores, List<String> order) =>
    [...order]..sort((a, b) {
        final diff = (scores[b] ?? 0) - (scores[a] ?? 0);
        return diff != 0 ? diff : order.indexOf(a) - order.indexOf(b);
      });

/// 1 for the top score; equal scores share a place.
int placeOf(String id, Map<String, int> scores, Iterable<String> everyone) =>
    1 + everyone.where((o) => (scores[o] ?? 0) > (scores[id] ?? 0)).length;

/// Everyone's score, ranked. It first shows [before], then slides rows into
/// their new places while the numbers count up to [after].
class Leaderboard extends StatefulWidget {
  const Leaderboard({
    super.key,
    required this.order,
    required this.before,
    required this.after,
    required this.me,
    required this.nameOf,
  });

  final List<String> order;
  final Map<String, int> before;
  final Map<String, int> after;
  final String me;
  final String Function(String id) nameOf;

  @override
  State<Leaderboard> createState() => _LeaderboardState();
}

class _LeaderboardState extends State<Leaderboard> {
  bool _showAfter = false;
  Timer? _delay;

  static const _rowHeight = 54.0;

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final order = widget.order;
    final scores = _showAfter ? widget.after : widget.before;
    final ranked = rankByScore(scores, order);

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
                  place: placeOf(id, scores, order),
                  id: id,
                  name: widget.nameOf(id),
                  isMe: id == widget.me,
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
    required this.place,
    required this.id,
    required this.name,
    required this.isMe,
    required this.from,
    required this.to,
    required this.gain,
    required this.theme,
  });

  final int place;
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
      color: isMe ? theme.colorScheme.primary.withValues(alpha: 0.1) : null,
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(place == 1 ? '👑' : '$place',
                style: Brand.display(theme.textTheme.titleMedium, 600)),
          ),
          PlayerAvatar(id: id, name: name, size: 32),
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
                style: Brand.display(theme.textTheme.labelLarge, 700)
                    ?.copyWith(color: playerColor(id))),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: from.toDouble(), end: to.toDouble()),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOut,
            builder: (context, v, _) => Text(
              '${v.round()}',
              style: Brand.display(theme.textTheme.titleLarge, 700),
            ),
          ),
        ],
      ),
    );
  }
}

/// The top three on blocks that rise one after another (third, second,
/// then first), with a bouncing crown on the winner.
class Podium extends StatefulWidget {
  const Podium({
    super.key,
    required this.ranked,
    required this.scores,
    required this.nameOf,
  });

  /// Highest first; only the first three are shown.
  final List<String> ranked;
  final Map<String, int> scores;
  final String Function(String id) nameOf;

  @override
  State<Podium> createState() => _PodiumState();
}

class _PodiumState extends State<Podium> with TickerProviderStateMixin {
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
    final scores = widget.scores;
    final ranked = widget.ranked.take(3).toList();
    if (ranked.isEmpty) return const SizedBox.shrink();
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
                  final place = placeOf(id, scores, widget.ranked);
                  final first = place == 1;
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
                          name: widget.nameOf(id),
                          size: first ? 52 : 42,
                        ),
                        const SizedBox(height: 4),
                        Text(widget.nameOf(id),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall),
                        Text('${scores[id] ?? 0}',
                            style: Brand.display(
                                theme.textTheme.titleMedium, 700)),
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
                              colors: [color, color.withValues(alpha: 0.55)],
                            ),
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(14)),
                          ),
                          child: t > 0.5
                              ? Text('$place',
                                  style: Brand.display(
                                          theme.textTheme.headlineMedium, 700)
                                      ?.copyWith(color: Colors.white))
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

/// An end-of-game title: "⚡ Fastest guess: Ana".
class Award {
  const Award({
    required this.emoji,
    required this.title,
    required this.playerId,
    required this.detail,
  });

  final String emoji;
  final String title;
  final String playerId;
  final String detail;
}

/// The end of a game: who won, the podium, awards, everyone's score and a
/// "Play again" button. Plays the fanfare when it appears.
class ResultsBoard extends StatelessWidget {
  const ResultsBoard({
    super.key,
    required this.order,
    required this.scores,
    required this.me,
    required this.nameOf,
    required this.onPlayAgain,
    this.awards = const [],
    this.subtitleOf,
    this.unit = 'points',
  });

  final List<String> order;
  final Map<String, int> scores;
  final String me;
  final String Function(String id) nameOf;
  final VoidCallback onPlayAgain;
  final List<Award> awards;
  final String Function(String id)? subtitleOf;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ranked = rankByScore(scores, order);
    final top = scores[ranked.firstOrNull] ?? 0;
    final winners = ranked.where((id) => (scores[id] ?? 0) == top).toList();
    final headline = winners.isEmpty
        ? 'Game over'
        : winners.length > 1
            ? 'It\'s a tie!'
            : winners.single == me
                ? 'You win!'
                : '${nameOf(winners.single)} wins!';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PlayOnce(sound: Sound.victory, buzz: true),
        PopIn(
          child: ShaderMask(
            shaderCallback: (r) => Brand.gradient.createShader(r),
            child: Text(headline,
                textAlign: TextAlign.center,
                style: theme.textTheme.displaySmall
                    ?.copyWith(color: Colors.white)),
          ),
        ),
        const SizedBox(height: 16),
        Podium(ranked: ranked, scores: scores, nameOf: nameOf),
        if (awards.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              for (final (i, a) in awards.indexed)
                PopIn(
                  delay: Duration(milliseconds: 1500 + 180 * i),
                  child: _AwardCard(award: a, name: nameOf(a.playerId)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              for (final (i, id) in ranked.indexed)
                PopIn(
                  delay: Duration(milliseconds: 1800 + 110 * i),
                  child: ListTile(
                    leading: SizedBox(
                      width: 66,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 26,
                            child: Text('${placeOf(id, scores, order)}',
                                style: Brand.display(
                                    theme.textTheme.titleMedium, 600)),
                          ),
                          PlayerAvatar(id: id, name: nameOf(id)),
                        ],
                      ),
                    ),
                    title: Text(nameOf(id) + (id == me ? ' (you)' : '')),
                    subtitle: subtitleOf == null ? null : Text(subtitleOf!(id)),
                    trailing: Text('${scores[id] ?? 0} $unit',
                        style: Brand.display(theme.textTheme.titleMedium, 700)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: onPlayAgain,
          icon: const Icon(Icons.replay_rounded),
          label: const Text('Play again'),
        ),
      ],
    );
  }
}

class _AwardCard extends StatelessWidget {
  const _AwardCard({required this.award, required this.name});

  final Award award;
  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = playerColor(award.playerId);
    return Container(
      width: 150,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.35),
            color.withValues(alpha: 0.12)
          ],
        ),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          Text(award.emoji, style: const TextStyle(fontSize: 30)),
          const SizedBox(height: 4),
          Text(award.title,
              textAlign: TextAlign.center,
              style: Brand.display(theme.textTheme.titleSmall, 600)),
          const SizedBox(height: 6),
          PlayerAvatar(id: award.playerId, name: name, size: 26),
          const SizedBox(height: 2),
          Text(name,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge),
          Text(award.detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// "Next: …" with a countdown to when it happens by itself.
class NextButton extends StatefulWidget {
  const NextButton({
    super.key,
    required this.label,
    required this.endsAt,
    required this.onPressed,
  });

  final String label;
  final DateTime? endsAt;
  final VoidCallback onPressed;

  @override
  State<NextButton> createState() => _NextButtonState();
}

class _NextButtonState extends State<NextButton> {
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
    final endsAt = widget.endsAt;
    final left = endsAt == null
        ? null
        : max(0,
            (endsAt.difference(DateTime.now()).inMilliseconds / 1000).ceil());
    return RepaintBoundary(
      child: FilledButton.icon(
        onPressed: widget.onPressed,
        icon: const Icon(Icons.arrow_forward_rounded),
        label: Text(left == null ? widget.label : '${widget.label}  ($left)'),
      ),
    );
  }
}
