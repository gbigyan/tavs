import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

/// A colour per player that stays the same all game. Player ids are `p1`,
/// `p2`, … so the number picks the colour, and someone leaving does not
/// recolour everyone else.
Color playerColor(String id) {
  const palette = [
    Color(0xFFFF6B6B), // coral
    Color(0xFF5B8CFF), // blue
    Color(0xFF2DD4BF), // mint
    Color(0xFFFFB020), // amber
    Color(0xFFB57BFF), // lilac
    Color(0xFF4ADE80), // green
    Color(0xFFFF7AC6), // pink
    Color(0xFF38BDF8), // sky
  ];
  final n = int.tryParse(id.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  return palette[(n - 1).abs() % palette.length];
}

/// Everyone in the room, so avatars can tell apart players whose names
/// start with the same letter. Provided once around a room's screens.
class PlayerRoster extends InheritedWidget {
  const PlayerRoster({super.key, required this.players, required super.child});

  final List<PlayerInfo> players;

  static List<PlayerInfo> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerRoster>()?.players ??
      const [];

  @override
  bool updateShouldNotify(PlayerRoster old) => old.players != players;
}

/// What goes in a player's avatar: their initial, or two letters ("Be",
/// "Bi") when someone else in [roster] shares the initial, or the initial
/// and a number when even that clashes.
String avatarLabel(String id, String name, List<PlayerInfo> roster) {
  String initial(String n) =>
      n.trim().isEmpty ? '?' : n.trim()[0].toUpperCase();
  String two(String n) {
    final t = n.trim();
    if (t.length < 2) return initial(t);
    return t[0].toUpperCase() + t[1].toLowerCase();
  }

  final mine = initial(name);
  final clash = roster.any((p) => p.id != id && initial(p.name) == mine);
  if (!clash) return mine;
  final label = two(name);
  final same = [
    for (final p in roster)
      if (two(p.name) == label) p.id,
  ];
  if (same.length <= 1) return label;
  return '$mine${same.indexOf(id) + 1}';
}

/// A round badge in the player's colour with their initial (or two letters
/// when initials clash, see [avatarLabel]).
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({
    super.key,
    required this.id,
    required this.name,
    this.size = 32,
    this.dimmed = false,
  });

  final String id;
  final String name;
  final double size;

  /// Greyed out, for someone who has lost connection.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final color = dimmed ? Colors.grey : playerColor(id);
    final label = avatarLabel(id, name, PlayerRoster.of(context));
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
            color: Colors.white.withValues(alpha: 0.85), width: size / 16),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.45),
            blurRadius: size / 4,
            offset: Offset(0, size / 14),
          ),
        ],
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Fredoka',
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: size * (label.length > 1 ? 0.36 : 0.46),
          height: 1,
        ),
      ),
    );
  }
}

/// A pill with a player's avatar and name, plus anything else to show
/// (a score, a badge). Highlighted for "the one drawing" and the like.
class PlayerChip extends StatelessWidget {
  const PlayerChip({
    super.key,
    required this.id,
    required this.name,
    this.trailing,
    this.leadingIcon,
    this.highlighted = false,
    this.dimmed = false,
    this.isMe = false,
  });

  final String id;
  final String name;
  final Widget? trailing;
  final IconData? leadingIcon;
  final bool highlighted;
  final bool dimmed;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = playerColor(id);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.fromLTRB(3, 3, 12, 3),
      decoration: BoxDecoration(
        color: highlighted
            ? color.withValues(alpha: 0.22)
            : theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: highlighted ? color : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerAvatar(id: id, name: name, size: 28, dimmed: dimmed),
          const SizedBox(width: 6),
          if (leadingIcon != null) ...[
            Icon(leadingIcon, size: 14, color: color),
            const SizedBox(width: 3),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 96),
            child: Text(
              isMe ? '$name (you)' : name,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: dimmed ? theme.disabledColor : null,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            DefaultTextStyle.merge(
              style: theme.textTheme.labelLarge?.copyWith(
                fontFamily: 'Fredoka',
                fontWeight: FontWeight.w700,
              ),
              child: trailing!,
            ),
          ],
        ],
      ),
    );
  }
}
