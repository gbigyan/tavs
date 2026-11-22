import 'package:flutter/material.dart';

/// Tavs' look: a vibrant violet with coral and sunny-yellow accents on a
/// deep night background, and Fredoka for anything game-like.
abstract final class Brand {
  static const violet = Color(0xFF7C3AED);
  static const violetLight = Color(0xFFB79CFF);
  static const coral = Color(0xFFFF6B6B);
  static const sun = Color(0xFFFFC93C);
  static const mint = Color(0xFF2DD4BF);
  static const night = Color(0xFF120D24);

  /// The signature gradient, for heroes, buttons and highlights.
  static const gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7C3AED), Color(0xFFDB2777), Color(0xFFFF8A4C)],
  );

  /// [style] in Fredoka at [weight] (it is a variable font, so the weight
  /// is set as a font variation as well).
  static TextStyle? display(TextStyle? style, double weight) => style?.copyWith(
        fontFamily: 'Fredoka',
        fontWeight: FontWeight.values[((weight / 100).round() - 1).clamp(0, 8)],
        fontVariations: [FontVariation.weight(weight)],
        letterSpacing: 0,
      );
}
