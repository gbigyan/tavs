/// The game's sound effects. They are synthesised on the fly (see
/// synth_web.dart), so there are no audio files to download.
enum Sound {
  /// A soft blip each second near the end of a timer.
  tick,

  /// Rising chime: someone got it.
  correct,

  /// Two quick notes: a near miss ("so close!").
  close,

  /// Falling notes: time ran out.
  timeUp,

  /// A bright "go": a new turn or round begins.
  turnStart,

  /// A pop: someone joined, a card appeared.
  pop,

  /// A click: a vote or choice was made.
  vote,

  /// A whoosh up: answers are revealed.
  reveal,

  /// A fanfare: the game is over.
  victory,

  /// A low buzz: caught out, or wrong.
  wrong,

  /// A balloon bursting: a short crack of noise.
  burst,

  /// A die rattling: a few quick clicks.
  dice,
}
