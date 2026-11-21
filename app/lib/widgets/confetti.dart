import 'dart:math';

import 'package:flutter/material.dart';

/// A one-shot burst of confetti that fills its parent and ignores touches.
/// Put it on top of a page in a [Stack]; it plays once when first built.
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({
    super.key,
    this.count = 90,
    this.origin = const Alignment(0, -0.3),
    this.duration = const Duration(milliseconds: 2200),
  });

  final int count;

  /// Where the pieces fly out from.
  final Alignment origin;
  final Duration duration;

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.duration)..forward();
  late final List<_Piece> _pieces = _makePieces(widget.count);

  static const _colors = [
    Color(0xFFE91E63),
    Color(0xFFFFC107),
    Color(0xFF03A9F4),
    Color(0xFF4CAF50),
    Color(0xFF9C27B0),
    Color(0xFFFF5722),
  ];

  static List<_Piece> _makePieces(int count) {
    final rng = Random();
    return List.generate(count, (_) {
      // Mostly upwards, fanning out to both sides.
      final angle = -pi / 2 + (rng.nextDouble() - 0.5) * pi * 0.9;
      final speed = 0.55 + rng.nextDouble() * 0.75;
      return _Piece(
        velocity: Offset(cos(angle), sin(angle)) * speed,
        spin: (rng.nextDouble() - 0.5) * 18,
        size: 5 + rng.nextDouble() * 6,
        color: _colors[rng.nextInt(_colors.length)],
        round: rng.nextBool(),
        wobble: rng.nextDouble() * pi * 2,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ConfettiPainter(_controller, _pieces, widget.origin),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _Piece {
  _Piece({
    required this.velocity,
    required this.spin,
    required this.size,
    required this.color,
    required this.round,
    required this.wobble,
  });

  /// In "screen heights per second", so it looks the same on any size.
  final Offset velocity;
  final double spin;
  final double size;
  final Color color;
  final bool round;
  final double wobble;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.animation, this.pieces, this.origin)
      : super(repaint: animation);

  final Animation<double> animation;
  final List<_Piece> pieces;
  final Alignment origin;

  static const _gravity = 1.6;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value * 2.2; // Seconds of simulated flight.
    if (animation.isCompleted) return;
    final start = origin.alongSize(size);
    final scale = size.height;
    final fade = (1 - animation.value * animation.value).clamp(0.0, 1.0);
    final paint = Paint();

    for (final p in pieces) {
      final x = start.dx +
          p.velocity.dx * scale * t * 0.6 +
          sin(t * 6 + p.wobble) * 6;
      final y = start.dy +
          p.velocity.dy * scale * t +
          0.5 * _gravity * scale * t * t * 0.35;
      if (y > size.height + 20) continue;
      paint.color = p.color.withValues(alpha: fade);
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(p.spin * t);
      if (p.round) {
        canvas.drawCircle(Offset.zero, p.size / 2, paint);
      } else {
        canvas.drawRect(
          Rect.fromCenter(
              center: Offset.zero, width: p.size, height: p.size * 0.55),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => false;
}
