import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:game_core/game_core.dart';

import '../host/local_host.dart';
import '../net/game_client.dart';
import '../net/saved_session.dart';
import '../net/server_url.dart';
import 'room_screen.dart';

/// Games offered on the home screen, with a one-line pitch each. The first
/// is selected to start with.
const _gameChoices = [
  (
    id: 'sketch',
    icon: Icons.brush,
    pitch: '2 to 8 players. Take turns drawing a secret word while everyone '
        'else races to guess it.'
  ),
  (
    id: 'in_sync',
    icon: Icons.favorite,
    pitch: 'Answer the same questions apart, and see how well you match.'
  ),
  (
    id: 'who_is_it',
    icon: Icons.person_search,
    pitch: 'One of you becomes someone secret. The other has 20 yes/no '
        'questions to work out who.'
  ),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _port = 8080;

  final _name = TextEditingController();
  final _code = TextEditingController(text: inviteCodeFromLink());
  // Only shown in the native app; the web app talks to the server it came from.
  final _host = TextEditingController(text: '127.0.0.1:$_port');
  bool _busy = false;

  /// True while checking for, and rejoining, a game held before a refresh.
  /// The form stays hidden meanwhile so it does not flash up.
  bool _resuming = true;
  String _gameId = _gameChoices.first.id;

  /// Opened from an invite link to a live room: lead with joining. Turns
  /// off if the room has ended, or the player chooses to start a new game.
  late bool _invited = _code.text.isNotEmpty;

  /// The invited room's game, as the server reports it.
  String? _invitedGameId;

  @override
  void initState() {
    super.initState();
    _resumeSavedSession();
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
    super.dispose();
  }

  Uri _serverUrl() =>
      kIsWeb ? webServerUrl() : Uri.parse('ws://${_host.text.trim()}/ws');

  String? _validName() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _toast('Enter your name first');
      return null;
    }
    return name;
  }

  Future<void> _create() async {
    final name = _validName();
    if (name == null) return;
    await _enter(GameClient(_serverUrl()), (c) => c.create(name, _gameId));
  }

  Future<void> _hostHere() async {
    final name = _validName();
    if (name == null) return;
    setState(() => _busy = true);
    try {
      final lanIp = await LocalHost.start(port: _port);
      await _enter(
        GameClient(Uri.parse('ws://127.0.0.1:$_port/ws')),
        (c) => c.create(name, _gameId),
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
      return;
    }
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

  /// " Sketch It" when we know the invited room's game.
  String _invitedGame() {
    final name = games[_invitedGameId ?? inviteGameFromLink()]?.displayName;
    return name == null ? '' : ' $name';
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
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(_invited ? 'Checking your invite…' : 'Rejoining your game…',
                  style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      );
    }

    final createButton = _invited
        ? TextButton(
            // Show the game picker rather than creating a room straight away.
            onPressed: _busy ? null : () => setState(() => _invited = false),
            child: const Text('Start a new game instead'),
          )
        : FilledButton.icon(
            onPressed: _busy ? null : _create,
            icon: Icon(_gameChoices.firstWhere((g) => g.id == _gameId).icon),
            label: const Text('Start a new game'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          );

    final pitch = _gameChoices.firstWhere((g) => g.id == _gameId).pitch;
    final gamePicker = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<String>(
          segments: [
            for (final g in _gameChoices)
              ButtonSegment(
                value: g.id,
                // Text only, so three names fit on one line on a phone.
                label: Text(
                  games[g.id]?.displayName ?? g.id,
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
          ],
          selected: {_gameId},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _gameId = s.first),
        ),
        const SizedBox(height: 8),
        Text(
          pitch,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );

    final joinSection = [
      TextField(
        controller: _code,
        textCapitalization: TextCapitalization.characters,
        maxLength: 4,
        decoration: const InputDecoration(
          labelText: 'Room code',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (_) => _join(),
      ),
      const SizedBox(height: 4),
      _invited
          ? FilledButton(
              onPressed: _busy ? null : _join,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              child: const Text('Join room'),
            )
          : FilledButton.tonal(
              onPressed: _busy ? null : _join,
              child: const Text('Join room'),
            ),
    ];

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Tavs',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.displaySmall),
                  const SizedBox(height: 8),
                  Text(
                    _invited
                        ? 'You\'re invited to play${_invitedGame()}.'
                        : 'Little games for two, wherever you both are.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 32),
                  TextField(
                    controller: _name,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Your name',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _invited ? _join() : _create(),
                  ),
                  const SizedBox(height: 24),
                  if (_invited)
                    ...joinSection
                  else ...[
                    gamePicker,
                    const SizedBox(height: 16),
                    createButton,
                  ],
                  if (LocalHost.supported) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _hostHere,
                      icon: const Icon(Icons.wifi_tethering),
                      label: const Text('Host on this device (offline)'),
                    ),
                  ],
                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 16),
                  if (_invited) createButton else ...joinSection,
                  if (!kIsWeb) ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: _host,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Server address',
                        helperText: 'IP:port of the host device or server',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  if (_busy) ...[
                    const SizedBox(height: 24),
                    const Center(child: CircularProgressIndicator()),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
