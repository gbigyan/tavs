import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sound.dart';
import 'synth_stub.dart' if (dart.library.js_interop) 'synth_web.dart' as synth;

export 'sound.dart';

/// Sound effects and vibration, with a mute switch that is remembered.
abstract final class Sfx {
  static const _key = 'tavs.muted';

  /// Whether sound is off. Saved on this device.
  static final muted = ValueNotifier<bool>(false);

  static Future<void> loadPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      muted.value = prefs.getBool(_key) ?? false;
    } catch (_) {}
  }

  static Future<void> toggle() async {
    muted.value = !muted.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, muted.value);
    } catch (_) {}
  }

  static void play(Sound sound) {
    if (!muted.value) synth.playSound(sound);
  }

  /// A short buzz for big moments, on phones that can (not when muted).
  static void buzz([int milliseconds = 60]) {
    if (!muted.value) synth.vibrate(milliseconds);
  }
}

/// Plays [sound] once when it is first built: put it in a page that only
/// appears for the moment the sound belongs to (a reveal, the results).
class PlayOnce extends StatefulWidget {
  const PlayOnce({
    super.key,
    required this.sound,
    this.buzz = false,
    this.child = const SizedBox.shrink(),
  });

  final Sound sound;
  final bool buzz;
  final Widget child;

  @override
  State<PlayOnce> createState() => _PlayOnceState();
}

class _PlayOnceState extends State<PlayOnce> {
  @override
  void initState() {
    super.initState();
    Sfx.play(widget.sound);
    if (widget.buzz) Sfx.buzz(80);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A speaker button that mutes and unmutes the game.
class MuteButton extends StatelessWidget {
  const MuteButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: Sfx.muted,
      builder: (context, muted, _) => IconButton(
        tooltip: muted ? 'Sound off. Tap to turn on' : 'Sound on. Tap to mute',
        icon: Icon(muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
        onPressed: () async {
          await Sfx.toggle();
          if (!Sfx.muted.value) Sfx.play(Sound.pop);
        },
      ),
    );
  }
}
