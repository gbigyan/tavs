import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/sfx.dart';
import '../games/catalog.dart';
import '../host/local_host.dart';
import '../net/game_client.dart';
import '../net/saved_session.dart';
import '../net/server_url.dart';
import '../theme/brand.dart';
import '../widgets/game_ui.dart';
import 'room_screen.dart';

/// The landing page: pick a game, or join one with a code or invite link.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _port = 8080;
  static const _nameKey = 'tavs.name';

  final _name = TextEditingController();
  final _code = TextEditingController(text: inviteCodeFromLink());
  // Only shown in the native app; the web app talks to the server it came from.
  final _host = TextEditingController(text: '127.0.0.1:$_port');
  final _nameFocus = FocusNode();
  bool _busy = false;

  /// Bumped to shake the name field when someone tries to play without one.
  int _nameShake = 0;

  /// True while checking for, and rejoining, a game held before a refresh.
  /// The page stays hidden meanwhile so it does not flash up.
  bool _resuming = true;

  /// Opened from an invite link to a live room: lead with joining. Turns
  /// off if the room has ended, or the player chooses to start a new game.
  late bool _invited = _code.text.isNotEmpty;

  /// The invited room's game, as the server reports it.
  String? _invitedGameId;

  @override
  void initState() {
    super.initState();
    _loadName();
    _resumeSavedSession();
  }

  Future<void> _loadName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_nameKey);
      if (saved != null && _name.text.isEmpty && mounted) _name.text = saved;
    } catch (_) {}
  }

  Future<void> _saveName(String name) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_nameKey, name);
    } catch (_) {}
  }

  /// After a refresh or restart, go straight back to the seat you held,
  /// unless the page was opened with an invite to a different room.
  Future<void> _resumeSavedSession() async {
    try {
      final saved = await SavedSession.load();
      if (saved == null || !mounted) return;
      if (_invited && _code.text.toUpperCase() != saved.code) return;
      _name.text = saved.name;
      await _enter(
        GameClient(Uri.parse(saved.url)),
        (c) => c.rejoin(saved.code, saved.name, saved.token),
        resuming: true,
      );
    } finally {
      if (mounted && _invited) await _checkInvite();
      if (mounted) setState(() => _resuming = false);
    }
  }

  /// An old invite link can point at a room that has ended. Ask the server
  /// first, and if the room is gone, offer the game picker instead.
  Future<void> _checkInvite() async {
    final code = _code.text.trim().toUpperCase();
    final info = await lookupRoom(code);
    if (!mounted || info == null) return;
    if (info.exists) {
      setState(() => _invitedGameId = info.gameId);
    } else {
      _roomGone(code);
    }
  }

  /// Switches from "join this room" to "pick a game".
  void _roomGone(String code) {
    setState(() {
      _invited = false;
      _code.clear();
    });
    _toast('Room $code has ended. Pick a game to start a new one.');
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _host.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Uri _serverUrl() =>
      kIsWeb ? webServerUrl() : Uri.parse('ws://${_host.text.trim()}/ws');

  String? _validName() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameShake++);
      _nameFocus.requestFocus();
      _toast('Pop your name in first');
      Sfx.play(Sound.wrong);
      return null;
    }
    _saveName(name);
    return name;
  }

  Future<void> _create(String gameId) async {
    final name = _validName();
    if (name == null) return;
    Sfx.play(Sound.pop);
    await _enter(GameClient(_serverUrl()), (c) => c.create(name, gameId));
  }

  Future<void> _hostHere(String gameId) async {
    final name = _validName();
    if (name == null) return;
    setState(() => _busy = true);
    try {
      final lanIp = await LocalHost.start(port: _port);
      await _enter(
        GameClient(Uri.parse('ws://127.0.0.1:$_port/ws')),
        (c) => c.create(name, gameId),
        shareAddress: '$lanIp:$_port',
      );
    } catch (e) {
      _toast('Could not start hosting: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    final name = _validName();
    if (name == null) return;
    final code = _code.text.trim().toUpperCase();
    if (code.length != 4) {
      _toast('Room codes are 4 letters');
      Sfx.play(Sound.wrong);
      return;
    }
    Sfx.play(Sound.pop);
    await _enter(GameClient(_serverUrl()), (c) => c.join(code, name));
  }

  /// Connects, waits for the host to accept or reject, then opens the room.
  Future<void> _enter(
    GameClient client,
    Future<void> Function(GameClient) start, {
    String? shareAddress,
    bool resuming = false,
  }) async {
    setState(() => _busy = true);
    await start(client);
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (client.status == ConnectionStatus.connecting &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted) {
      client.dispose();
      return;
    }
    setState(() => _busy = false);

    if (!client.inRoom) {
      if (resuming) {
        await SavedSession.clear();
        _toast('That game has ended. Start a new one.');
      } else if (_invited && client.error == 'Room not found') {
        _roomGone(_code.text.trim().toUpperCase());
      } else {
        _toast(client.error ?? 'Could not join');
      }
      client.dispose();
      return;
    }
    // A room on this device's own host ends with the app, so skip it.
    final token = client.token;
    if (shareAddress == null && token != null) {
      await SavedSession(
        url: client.url.toString(),
        code: client.code!,
        name: client.name,
        token: token,
      ).save();
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => RoomScreen(client: client, shareAddress: shareAddress),
    ));
    // Covers the system back gesture as well as the Leave button.
    await SavedSession.clear();
    await client.leave();
    client.dispose();
    if (shareAddress != null) await LocalHost.stop();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_resuming) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _DieLogo(size: 72),
              const SizedBox(height: 20),
              Text(_invited ? 'Checking your invite…' : 'Rejoining your game…',
                  style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final invitedGame = gameInfo(_invitedGameId ?? inviteGameFromLink());

    return Scaffold(
      // On the web the page background and its glow are drawn by the
      // browser (web/index.html), once, instead of by Flutter every frame.
      backgroundColor: kIsWeb ? Colors.transparent : null,
      body: Stack(
        children: [
          const Positioned.fill(child: _Backdrop()),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              // Its own layer, so scrolling moves the page instead of
              // redrawing every card on every frame.
              child: RepaintBoundary(
                  child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(
                        alignment: Alignment.centerRight,
                        child: MuteButton(),
                      ),
                      const _Hero(),
                      const SizedBox(height: 28),
                      _Shake(
                        trigger: _nameShake,
                        child: TextField(
                          controller: _name,
                          focusNode: _nameFocus,
                          textCapitalization: TextCapitalization.words,
                          maxLength: 20,
                          style: theme.textTheme.titleMedium,
                          decoration: const InputDecoration(
                            hintText: 'Your name',
                            prefixIcon: Icon(Icons.badge_outlined),
                            counterText: '',
                          ),
                          onSubmitted: (_) {
                            if (_invited) _join();
                          },
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (_invited)
                        _InviteCard(
                          code: _code.text.toUpperCase(),
                          game: invitedGame,
                          busy: _busy,
                          onJoin: _join,
                          onNewGame: () => setState(() => _invited = false),
                        )
                      else ...[
                        // Joining comes first: it is what most people
                        // opening the page came to do.
                        _SectionTitle(
                            icon: Icons.vpn_key_rounded,
                            text: 'Got a room code?'),
                        const SizedBox(height: 12),
                        _JoinPanel(
                          code: _code,
                          busy: _busy,
                          onJoin: _join,
                          wide: width >= 460,
                        ),
                        const SizedBox(height: 28),
                        _SectionTitle(
                            icon: Icons.sports_esports_rounded,
                            text: 'Or start a new game'),
                        const SizedBox(height: 12),
                        _GameGrid(
                          columns: width >= 560 ? 2 : 1,
                          busy: _busy,
                          onPlay: _create,
                          onHostHere: LocalHost.supported ? _hostHere : null,
                        ),
                      ],
                      if (_busy) ...[
                        const SizedBox(height: 20),
                        const Center(child: CircularProgressIndicator()),
                      ],
                      const SizedBox(height: 32),
                      const _HowItWorks(),
                      if (!kIsWeb) ...[
                        const SizedBox(height: 24),
                        ExpansionTile(
                          title: const Text('Advanced'),
                          children: [
                            TextField(
                              controller: _host,
                              keyboardType: TextInputType.url,
                              decoration: const InputDecoration(
                                hintText: 'Server address (IP:port)',
                                prefixIcon: Icon(Icons.dns_outlined),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              )),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hero
// ---------------------------------------------------------------------------

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        const _DieLogo(size: 96),
        const SizedBox(height: 14),
        ShaderMask(
          shaderCallback: (r) => Brand.gradient.createShader(r),
          child: Text(
            'Tavs',
            style: Brand.display(theme.textTheme.displayLarge, 700)?.copyWith(
              color: Colors.white,
              fontSize: 72,
              height: 1,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Party games with friends, wherever you are.',
          textAlign: TextAlign.center,
          style: Brand.display(theme.textTheme.titleLarge, 500),
        ),
        const SizedBox(height: 6),
        Text(
          'No downloads. No sign-ups. Just share a link and play.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// The Tavs die (pips in a T), gently bobbing and tilting.
class _DieLogo extends StatefulWidget {
  const _DieLogo({required this.size});

  final double size;

  @override
  State<_DieLogo> createState() => _DieLogoState();
}

class _DieLogoState extends State<_DieLogo>
    with SingleTickerProviderStateMixin {
  // One bounce when the page opens, then still. A never-ending animation
  // makes the browser redraw the whole page every frame, which is what made
  // the landing page sluggish on phones.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final pip = s * 0.16;
    // Three pips across the top, two down the middle: a T.
    const spots = [
      (0.27, 0.27),
      (0.5, 0.27),
      (0.73, 0.27),
      (0.5, 0.5),
      (0.5, 0.73)
    ];
    final die = Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFEDE6FF)],
        ),
        borderRadius: BorderRadius.circular(s * 0.24),
        boxShadow: [
          BoxShadow(
            color: Brand.violet.withValues(alpha: 0.55),
            blurRadius: s * 0.35,
            offset: Offset(0, s * 0.1),
          ),
        ],
      ),
      child: Stack(
        children: [
          for (final (x, y) in spots)
            Positioned(
              left: s * x - pip / 2,
              top: s * y - pip / 2,
              child: Container(
                width: pip,
                height: pip,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF5B21B6), Color(0xFF1E1240)],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    // Both boundaries matter: the die is drawn once and only moved, and
    // moving it does not redraw the rest of the page.
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          // Drops in, bounces, and settles at a jaunty tilt.
          final drop = Curves.bounceOut.transform(_c.value);
          final spin = Curves.easeOutBack.transform(_c.value);
          return Transform.translate(
            offset: Offset(0, -40 * (1 - drop)),
            child: Transform.rotate(angle: -0.9 + 0.75 * spin, child: child),
          );
        },
        child: RepaintBoundary(child: die),
      ),
    );
  }
}

/// Game doodles scattered behind the page. Drawn once and never animated:
/// a backdrop that moved every frame forced the whole page, cards and
/// shadows included, to be redrawn 60 times a second.
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  static const _doodles = [
    '🎲',
    '✏️',
    '⭐',
    '🎮',
    '❓',
    '🃏',
    '🏆',
    '🎯',
    '💬',
    '🎨',
    '🕵️',
    '🎉',
  ];

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: Stack(
          children: [
            // A soft glow behind the hero. The web page draws its own in CSS:
            // a large gradient redrawn every frame is costly there.
            if (!kIsWeb)
              Positioned(
                top: -160,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 560,
                    height: 420,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [
                        Brand.violet.withValues(alpha: 0.35),
                        Brand.violet.withValues(alpha: 0),
                      ]),
                    ),
                  ),
                ),
              ),
            // Faded through the text colour rather than an Opacity layer:
            // a full-screen layer would be composited on every scroll frame.
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, box) => Stack(
                  children: [
                    for (var i = 0; i < _doodles.length; i++)
                      _doodle(i, box.biggest),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _doodle(int i, Size size) {
    // Fixed, scattered positions: the same on every visit.
    final rng = Random(i * 7919);
    return Positioned(
      left: rng.nextDouble() * size.width - 16,
      top: rng.nextDouble() * size.height - 16,
      child: Transform.rotate(
        angle: (rng.nextDouble() - 0.5) * 0.8,
        child: Text(_doodles[i],
            style: TextStyle(
              fontSize: 24 + 12 * rng.nextDouble(),
              color: Colors.white.withValues(alpha: 0.18),
            )),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Picking a game
// ---------------------------------------------------------------------------

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Text(text, style: Brand.display(theme.textTheme.titleLarge, 600)),
      ],
    );
  }
}

class _GameGrid extends StatelessWidget {
  const _GameGrid({
    required this.columns,
    required this.busy,
    required this.onPlay,
    this.onHostHere,
  });

  final int columns;
  final bool busy;
  final ValueChanged<String> onPlay;

  /// Native app only: host offline on this device.
  final ValueChanged<String>? onHostHere;

  @override
  Widget build(BuildContext context) {
    final cards = [
      for (final (i, g) in availableGames.indexed)
        PopIn(
          delay: Duration(milliseconds: 80 * i),
          child: _GameCard(
            game: g,
            busy: busy,
            onPlay: () => onPlay(g.id),
            onHostHere: onHostHere == null ? null : () => onHostHere!(g.id),
          ),
        ),
    ];
    if (columns == 1) {
      return Column(
        children: [
          for (final c in cards)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final cardWidth = (box.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final c in cards) SizedBox(width: cardWidth, child: c),
          ],
        );
      },
    );
  }
}

/// A big, colourful card for one game. The whole card is the play button.
class _GameCard extends StatefulWidget {
  const _GameCard({
    required this.game,
    required this.busy,
    required this.onPlay,
    this.onHostHere,
  });

  final GameInfo game;
  final bool busy;
  final VoidCallback onPlay;
  final VoidCallback? onHostHere;

  @override
  State<_GameCard> createState() => _GameCardState();
}

class _GameCardState extends State<_GameCard> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final g = widget.game;
    final scale = _down ? 0.97 : (_hover ? 1.02 : 1.0);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.busy ? null : widget.onPlay,
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: Semantics(
            button: true,
            label: 'Play ${g.name}',
            child: Container(
              constraints: const BoxConstraints(minHeight: 150),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: g.colors,
                ),
                boxShadow: [
                  BoxShadow(
                    color: g.colors.last.withValues(alpha: _hover ? 0.55 : 0.3),
                    blurRadius: _hover ? 28 : 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    right: -6,
                    top: -10,
                    child: Transform.rotate(
                      angle: 0.2,
                      child:
                          Text(g.emoji, style: const TextStyle(fontSize: 64)),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(g.name,
                          style:
                              Brand.display(theme.textTheme.headlineSmall, 700)
                                  ?.copyWith(color: Colors.white)),
                      const SizedBox(height: 6),
                      Padding(
                        // Clear of the emoji in the corner.
                        padding: const EdgeInsets.only(right: 72),
                        child: Text(g.pitch,
                            style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white.withValues(alpha: 0.92))),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _Badge(
                                    icon: Icons.group_rounded, text: g.players),
                                _Badge(
                                    icon: Icons.schedule_rounded,
                                    text: g.minutes),
                                if (g.origin != null)
                                  _Badge(
                                      icon: Icons.public_rounded,
                                      text: g.origin!),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.play_arrow_rounded,
                                    size: 18, color: g.colors.last),
                                Text('Play',
                                    style: Brand.display(
                                            theme.textTheme.labelLarge, 700)
                                        ?.copyWith(color: g.colors.last)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (widget.onHostHere != null)
                        TextButton.icon(
                          onPressed: widget.busy ? null : widget.onHostHere,
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.white),
                          icon: const Icon(Icons.wifi_tethering, size: 18),
                          label: const Text('Host offline on this device'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 4),
          Flexible(
            child: Text(text,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Joining
// ---------------------------------------------------------------------------

class _JoinPanel extends StatelessWidget {
  const _JoinPanel({
    required this.code,
    required this.busy,
    required this.onJoin,
    required this.wide,
  });

  final TextEditingController code;
  final bool busy;
  final VoidCallback onJoin;

  /// Code and button side by side, rather than stacked.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final button = FilledButton.icon(
      onPressed: busy ? null : onJoin,
      style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
      icon: const Icon(Icons.login_rounded),
      label: const Text('Join'),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: wide
            ? Row(
                children: [
                  Expanded(
                      child: CodeBoxes(controller: code, onSubmitted: onJoin)),
                  const SizedBox(width: 12),
                  button,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CodeBoxes(controller: code, onSubmitted: onJoin),
                  const SizedBox(height: 10),
                  button,
                ],
              ),
      ),
    );
  }
}

/// Four big letter boxes for a room code, typed into one hidden field.
class CodeBoxes extends StatefulWidget {
  const CodeBoxes({super.key, required this.controller, this.onSubmitted});

  final TextEditingController controller;
  final VoidCallback? onSubmitted;

  @override
  State<CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<CodeBoxes> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _focus.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = widget.controller.text.toUpperCase();
    return Stack(
      children: [
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      width: 2,
                      color: _focus.hasFocus && i == min(text.length, 3)
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outlineVariant
                              .withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    i < text.length ? text[i] : '',
                    style: Brand.display(theme.textTheme.headlineMedium, 700),
                  ),
                ),
              ),
            ],
          ],
        ),
        // The real input, invisible, over the boxes.
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              maxLength: 4,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[a-zA-Z]')),
              ],
              showCursor: false,
              decoration: const InputDecoration(
                counterText: '',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              onSubmitted: (_) => widget.onSubmitted?.call(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Opened from an invite link: the room, its game, and a big Join button.
class _InviteCard extends StatelessWidget {
  const _InviteCard({
    required this.code,
    required this.game,
    required this.busy,
    required this.onJoin,
    required this.onNewGame,
  });

  final String code;
  final GameInfo? game;
  final bool busy;
  final VoidCallback onJoin;
  final VoidCallback onNewGame;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = game?.colors ?? const [Brand.violet, Brand.coral];
    return PopIn(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
          boxShadow: [
            BoxShadow(
              color: colors.last.withValues(alpha: 0.4),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(game?.emoji ?? '🎉',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 52)),
            Text('You\'re invited!',
                textAlign: TextAlign.center,
                style: Brand.display(theme.textTheme.headlineMedium, 700)
                    ?.copyWith(color: Colors.white)),
            const SizedBox(height: 4),
            Text(
              game == null
                  ? 'Join room $code'
                  : 'Join ${game!.name} in room $code',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: busy ? null : onJoin,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: colors.last,
              ),
              icon: const Icon(Icons.login_rounded),
              label: const Text('Join the game'),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: busy ? null : onNewGame,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: const Text('Start a new game instead'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pick a game → share the link → play.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const steps = [
      ('🎲', 'Pick a game', 'Choose what to play tonight'),
      ('🔗', 'Share the link', 'Friends join from any phone or laptop'),
      ('🏆', 'Play!', 'Points, podiums and bragging rights'),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (emoji, title, text) in steps)
              Expanded(
                child: Column(
                  children: [
                    Text(emoji, style: const TextStyle(fontSize: 28)),
                    const SizedBox(height: 4),
                    Text(title,
                        textAlign: TextAlign.center,
                        style: Brand.display(theme.textTheme.titleSmall, 600)),
                    const SizedBox(height: 2),
                    Text(text,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shakes its child sideways whenever [trigger] changes.
class _Shake extends StatelessWidget {
  const _Shake({required this.trigger, required this.child});

  final int trigger;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey(trigger),
      tween: Tween(begin: trigger == 0 ? 0 : 1, end: 0),
      duration: const Duration(milliseconds: 500),
      builder: (context, v, child) => Transform.translate(
        offset: Offset(sin(v * pi * 8) * 10 * v, 0),
        child: child,
      ),
      child: child,
    );
  }
}
