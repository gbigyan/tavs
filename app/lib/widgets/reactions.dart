import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../audio/sfx.dart';
import '../net/game_client.dart';
import 'player_avatar.dart';

/// The react button: opens a small dialog of emoji. Picking one sends it
/// to the room and closes the dialog.
class ReactButton extends StatelessWidget {
  const ReactButton({super.key, required this.client});

  final GameClient client;

  Future<void> _open(BuildContext context) async {
    final emoji = await showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: 4 * 64,
            child: Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (final emoji in reactionEmojis)
                  Semantics(
                    button: true,
                    label: 'React with $emoji',
                    child: InkResponse(
                      onTap: () => Navigator.pop(context, emoji),
                      radius: 30,
                      child: SizedBox(
                        width: 64,
                        height: 64,
                        child: Center(
                          child:
                              Text(emoji, style: const TextStyle(fontSize: 36)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (emoji != null) client.react(emoji);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'React',
      onPressed: () => _open(context),
      icon: const Icon(Icons.add_reaction_outlined),
    );
  }
}

/// Shows reactions floating up over [child] as they arrive: the emoji,
/// with the sender's name beneath it. Never blocks taps on the game.
class ReactionLayer extends StatefulWidget {
  const ReactionLayer({super.key, required this.client, required this.child});

  final GameClient client;
  final Widget child;

  @override
  State<ReactionLayer> createState() => _ReactionLayerState();
}

class _ReactionLayerState extends State<ReactionLayer> {
  StreamSubscription<Reaction>? _sub;
  final _floating = <_Floating>[];
  final _random = Random();
  int _nextKey = 0;

  /// More than this at once and the oldest make way.
  static const _max = 24;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(ReactionLayer old) {
    super.didUpdateWidget(old);
    if (!identical(old.client, widget.client)) {
      _sub?.cancel();
      _listen();
    }
  }

  void _listen() {
    _sub = widget.client.reactions.listen((r) {
      if (!mounted) return;
      if (r.from != widget.client.playerId) Sfx.play(Sound.pop);
      final name = widget.client.players
          .firstWhere((p) => p.id == r.from,
              orElse: () => PlayerInfo(id: r.from, name: '', connected: true))
          .name;
      setState(() {
        if (_floating.length >= _max) _floating.removeAt(0);
        _floating.add(_Floating(
          key: _nextKey++,
          emoji: r.emoji,
          from: r.from,
          name: r.from == widget.client.playerId ? 'You' : name,
          x: 0.12 + _random.nextDouble() * 0.76,
          sway: (_random.nextDouble() - 0.5) * 2,
        ));
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        Positioned.fill(
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, box) => Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final f in _floating)
                    _FloatingEmoji(
                      key: ValueKey(f.key),
                      floating: f,
                      area: box.biggest,
                      onDone: () => setState(() => _floating.remove(f)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Floating {
  _Floating({
    required this.key,
    required this.emoji,
    required this.from,
    required this.name,
    required this.x,
    required this.sway,
  });

  final int key;
  final String emoji;
  final String from;
  final String name;

  /// Where across the screen it rises, 0 to 1.
  final double x;

  /// How far, and which way, it drifts as it rises.
  final double sway;
}

class _FloatingEmoji extends StatefulWidget {
  const _FloatingEmoji({
    super.key,
    required this.floating,
    required this.area,
    required this.onDone,
  });

  final _Floating floating;
  final Size area;
  final VoidCallback onDone;

  @override
  State<_FloatingEmoji> createState() => _FloatingEmojiState();
}

class _FloatingEmojiState extends State<_FloatingEmoji>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    })
    ..forward();

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.floating;
    final area = widget.area;
    final color = playerColor(f.from);
    return AnimatedBuilder(
      animation: _rise,
      builder: (context, child) {
        final t = _rise.value;
        // Pops in, floats up from the bottom with a gentle sway, fades out.
        final pop = t < 0.12 ? Curves.easeOutBack.transform(t / 0.12) : 1.0;
        final fade = t > 0.7 ? 1 - (t - 0.7) / 0.3 : 1.0;
        final y = area.height * (0.92 - 0.62 * Curves.easeOut.transform(t));
        final x = area.width * f.x + sin(t * pi * 2) * 18 * f.sway;
        return Positioned(
          left: x - 40,
          top: y - 40,
          width: 80,
          child: Opacity(
            opacity: fade.clamp(0.0, 1.0),
            child: Transform.scale(scale: pop, child: child),
          ),
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(f.emoji, style: const TextStyle(fontSize: 44)),
          if (f.name.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                f.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
