import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'audio/sfx.dart';
import 'screens/home_screen.dart';
import 'theme/brand.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _registerFontLicenses();
  await Sfx.loadPreference();
  runApp(const TavsApp());
}

class TavsApp extends StatelessWidget {
  const TavsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tavs',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      // A game looks its best on a dark stage.
      themeMode: ThemeMode.dark,
      home: const HomeScreen(),
    );
  }
}

/// Nunito for reading, Fredoka (round and playful) for anything that
/// should feel like a game: titles, headings, buttons, big numbers.
ThemeData _theme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.violet,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
  ).copyWith(
    primary: dark ? Brand.violetLight : Brand.violet,
    secondary: Brand.coral,
    onSecondary: Colors.white,
    tertiary: Brand.sun,
    onTertiary: const Color(0xFF3A2A00),
    surface: dark ? Brand.night : const Color(0xFFFBF8FF),
    surfaceContainerLowest: dark ? const Color(0xFF0C0819) : Colors.white,
    surfaceContainerLow:
        dark ? const Color(0xFF1A1430) : const Color(0xFFF5F0FF),
    surfaceContainer: dark ? const Color(0xFF211A3B) : const Color(0xFFEFE8FF),
    surfaceContainerHigh:
        dark ? const Color(0xFF2A2248) : const Color(0xFFE8DFFF),
    surfaceContainerHighest:
        dark ? const Color(0xFF342B56) : const Color(0xFFE1D6FF),
  );

  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: 'Nunito',
    scaffoldBackgroundColor: scheme.surface,
  );
  final t = base.textTheme;
  final radius = BorderRadius.circular(16);

  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: Brand.display(t.displayLarge, 700),
      displayMedium: Brand.display(t.displayMedium, 700),
      displaySmall: Brand.display(t.displaySmall, 700),
      headlineLarge: Brand.display(t.headlineLarge, 600),
      headlineMedium: Brand.display(t.headlineMedium, 600),
      headlineSmall: Brand.display(t.headlineSmall, 600),
      titleLarge: Brand.display(t.titleLarge, 600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      centerTitle: true,
      titleTextStyle:
          Brand.display(t.titleLarge, 600)?.copyWith(color: scheme.onSurface),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border:
          OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide:
            BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      floatingLabelBehavior: FloatingLabelBehavior.never,
      prefixIconColor: scheme.onSurfaceVariant,
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: Brand.display(t.titleMedium, 600)?.copyWith(fontSize: 17),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: Brand.display(t.titleMedium, 500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: Brand.display(t.titleSmall, 500)?.copyWith(fontSize: 15),
      ),
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: TextStyle(color: scheme.onSurface),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        textStyle: Brand.display(t.titleSmall, 500),
      ),
    ),
  );
}

/// The OFL asks for the licence to travel with the fonts; this lists them
/// on Flutter's licences page.
void _registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final family in ['Fredoka', 'Nunito']) {
      final text = await rootBundle.loadString('assets/fonts/$family-OFL.txt');
      yield LicenseEntryWithLineBreaks([family], text);
    }
  });
}
