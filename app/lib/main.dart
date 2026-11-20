import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';

void main() {
  _registerFontLicenses();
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
      home: const HomeScreen(),
    );
  }
}

/// Nunito for everything, Fraunces for the big expressive text: the app
/// title, question prompts, "In sync!" and results.
ThemeData _theme(Brightness brightness) {
  final base = ThemeData(
    colorSchemeSeed: Colors.pink,
    brightness: brightness,
    useMaterial3: true,
    fontFamily: 'Nunito',
  );
  TextStyle? serif(TextStyle? style) =>
      style?.copyWith(fontFamily: 'Fraunces', fontWeight: FontWeight.w600);
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: serif(t.displayLarge),
      displayMedium: serif(t.displayMedium),
      displaySmall: serif(t.displaySmall),
      headlineLarge: serif(t.headlineLarge),
      headlineMedium: serif(t.headlineMedium),
      headlineSmall: serif(t.headlineSmall),
      titleLarge: serif(t.titleLarge),
    ),
  );
}

/// The OFL asks for the licence to travel with the fonts; this lists them
/// on Flutter's licences page.
void _registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final family in ['Fraunces', 'Nunito']) {
      final text = await rootBundle.loadString('assets/fonts/$family-OFL.txt');
      yield LicenseEntryWithLineBreaks([family], text);
    }
  });
}
