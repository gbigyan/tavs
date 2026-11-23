import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'sound.dart';

web.AudioContext? _context;

/// (frequency in Hz, start offset in seconds, length in seconds)
typedef _Note = (double, double, double);

/// Plays [sound] with the browser's Web Audio API: a few shaped tones, no
/// files. Browsers only allow sound after the player has tapped something,
/// which is always true by the time a game is running.
void playSound(Sound sound) {
  try {
    final ctx = _context ??= web.AudioContext();
    if (ctx.state == 'suspended') ctx.resume();
    switch (sound) {
      case Sound.tick:
        _play(ctx, [(1320, 0, 0.05)], type: 'square', volume: 0.05);
      case Sound.correct:
        _play(
            ctx,
            [
              (523.25, 0, 0.22),
              (659.25, 0.08, 0.22),
              (783.99, 0.16, 0.24),
              (1046.5, 0.26, 0.42),
            ],
            type: 'triangle',
            volume: 0.22);
      case Sound.close:
        _play(ctx, [(880, 0, 0.09), (987.77, 0.1, 0.14)],
            type: 'sine', volume: 0.16);
      case Sound.timeUp:
        _play(ctx, [(392, 0, 0.22), (261.63, 0.2, 0.42)],
            type: 'triangle', volume: 0.2);
      case Sound.turnStart:
        _play(ctx, [(587.33, 0, 0.1), (880, 0.09, 0.18)],
            type: 'triangle', volume: 0.16);
      case Sound.pop:
        _play(ctx, [(660, 0, 0.05), (990, 0.04, 0.07)],
            type: 'sine', volume: 0.12);
      case Sound.vote:
        _play(ctx, [(740, 0, 0.06)], type: 'sine', volume: 0.12);
      case Sound.reveal:
        _play(ctx, [(440, 0, 0.12), (554.37, 0.08, 0.12), (659.25, 0.16, 0.2)],
            type: 'sine', volume: 0.15);
      case Sound.victory:
        _play(
            ctx,
            [
              (523.25, 0, 0.16),
              (659.25, 0.14, 0.16),
              (783.99, 0.28, 0.16),
              (1046.5, 0.44, 0.7),
              (783.99, 0.44, 0.7),
              (659.25, 0.44, 0.7),
            ],
            type: 'triangle',
            volume: 0.18);
      case Sound.wrong:
        _play(ctx, [(196, 0, 0.18), (174.61, 0.16, 0.3)],
            type: 'sawtooth', volume: 0.07);
      case Sound.burst:
        _noise(ctx, length: 0.28, volume: 0.5);
        _play(ctx, [(140, 0, 0.12)], type: 'sine', volume: 0.3);
      case Sound.dice:
        for (final at in [0.0, 0.07, 0.15, 0.26, 0.4]) {
          _noise(ctx, length: 0.035, volume: 0.25, at: at);
        }
    }
  } catch (_) {
    // No audio (blocked, unsupported): the game works fine without it.
  }
}

void _play(
  web.AudioContext ctx,
  List<_Note> notes, {
  required String type,
  required double volume,
}) {
  final now = ctx.currentTime;
  for (final (freq, start, length) in notes) {
    final at = now + start;
    final osc = ctx.createOscillator()..type = type;
    osc.frequency.setValueAtTime(freq, at);
    final gain = ctx.createGain();
    gain.gain
      ..setValueAtTime(0.0001, at)
      ..exponentialRampToValueAtTime(volume, at + 0.012)
      ..exponentialRampToValueAtTime(0.0001, at + length);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(at);
    osc.stop(at + length + 0.05);
  }
}

/// A crack of white noise that dies away fast, like a balloon popping.
void _noise(web.AudioContext ctx,
    {required double length, required double volume, double at = 0}) {
  final rate = ctx.sampleRate;
  final n = (rate * length).round();
  final random = Random();
  final samples = Float32List(n);
  for (var i = 0; i < n; i++) {
    final fade = pow(1 - i / n, 4).toDouble();
    samples[i] = (random.nextDouble() * 2 - 1) * fade;
  }
  final buffer = ctx.createBuffer(1, n, rate);
  buffer.copyToChannel(samples.toJS, 0);
  final source = ctx.createBufferSource()..buffer = buffer;
  final gain = ctx.createGain();
  gain.gain.setValueAtTime(volume, ctx.currentTime + at);
  source.connect(gain);
  gain.connect(ctx.destination);
  source.start(ctx.currentTime + at);
}

/// A short buzz on phones that support it (Android browsers).
void vibrate(int milliseconds) {
  try {
    web.window.navigator.vibrate(milliseconds.toJS);
  } catch (_) {}
}
