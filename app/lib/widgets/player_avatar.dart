import 'package:flutter/material.dart';

/// A colour per player that stays the same all game. Player ids are `p1`,
/// `p2`, … so the number picks the colour, and someone leaving does not
/// recolour everyone else.
Color playerColor(String id) {
  const palette = [
    Color(0xFFE91E63),
    Color(0xFF3F51B5),
    Color(0xFF009688),
    Color(0xFFFF9800),
    Color(0xFF9C27B0),
    Color(0xFF4CAF50),
    Color(0xFFF44336),
    Color(0xFF00BCD4),
  ];
  final n = int.tryParse(id.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  return palette[(n - 1).abs() % palette.length];
}

/// A round badge with the player's initial in their colour.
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
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.35),
            blurRadius: size / 5,
            offset: Offset(0, size / 16),
          ),
        ],
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.45,
          height: 1,
        ),
      ),
    );
  }
}
