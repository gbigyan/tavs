import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:game_core/game_core.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

enum ConnectionStatus { idle, connecting, inRoom, reconnecting, closed }

/// Connects to a host, keeps the latest room snapshot, and reconnects
/// automatically (with the seat token) if the connection drops.
class GameClient extends ChangeNotifier {
  GameClient(this.url);

  final Uri url;

  ConnectionStatus status = ConnectionStatus.idle;
  String? code;
  String? playerId;
  String? gameId;
  List<PlayerInfo> players = const [];
  Map<String, Object?> state = const {};

  /// When the game's timer runs out, by this device's clock, if one runs.
  DateTime? timerEndsAt;

  /// Last error from the host or the network, for display.
  String? error;

  /// Reactions as they arrive from the host, including your own.
  Stream<Reaction> get reactions => _reactions.stream;
  final _reactions = StreamController<Reaction>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  String? _token;
  String _name = '';
  bool _leaving = false;
  int _retries = 0;
  static const _maxRetries = 8;

  bool get inRoom => status == ConnectionStatus.inRoom;

  /// Secret that reclaims this seat after a drop. Set once in a room.
  String? get token => _token;

  /// Your name as sent to the host.
  String get name => _name;

  Future<void> create(String name, String gameId) {
    _name = name;
    return _open(CreateRoom(name: name, gameId: gameId));
  }

  Future<void> join(String code, String name) {
    _name = name;
    return _open(JoinRoom(code: code, name: name));
  }

  /// Takes back a seat held before, e.g. after a page refresh.
  Future<void> rejoin(String code, String name, String token) {
    _name = name;
    this.code = code;
    _token = token;
    return _open(JoinRoom(code: code, name: name, token: token));
  }

  void sendAction(Map<String, Object?> action) {
    if (!inRoom) return;
    _channel?.sink.add(SendAction(action).encode());
  }

  /// Starts the room over with [gameId], everyone included (the same game
  /// restarts it). Only works for the room's host.
  void switchGame(String gameId) {
    if (!inRoom) return;
    _channel?.sink.add(SwitchGame(gameId).encode());
  }

  /// Sends one of [reactionEmojis] to everyone in the room.
  void react(String emoji) {
    if (!inRoom) return;
    _channel?.sink.add(React(emoji).encode());
  }

  /// Removes [playerId] from the room. Only works for the room's host.
  void kick(String playerId) {
    if (!inRoom) return;
    _channel?.sink.add(KickPlayer(playerId).encode());
  }

  /// The room's host: whoever has been in it longest. The host can remove
  /// players and decide on restarts.
  bool get isHost => players.isNotEmpty && players.first.id == playerId;

  Future<void> leave() async {
    _leaving = true;
    if (inRoom) _channel?.sink.add(const LeaveRoom().encode());
    await _closeChannel();
    status = ConnectionStatus.closed;
    notifyListeners();
  }

  @override
  void dispose() {
    _leaving = true;
    _closeChannel();
    _reactions.close();
    super.dispose();
  }

  // -------------------------------------------------------------------------

  Future<void> _open(ClientMessage hello) async {
    _leaving = false;
    error = null;
    if (status != ConnectionStatus.reconnecting) {
      status = ConnectionStatus.connecting;
    }
    notifyListeners();

    try {
      final channel = WebSocketChannel.connect(url);
      await channel.ready.timeout(const Duration(seconds: 5));
      _channel = channel;
      _subscription = channel.stream.listen(
        _onData,
        onDone: () => _onDone(closeCode: channel.closeCode),
        onError: (Object _) {},
        cancelOnError: true,
      );
      channel.sink.add(hello.encode());
    } catch (_) {
      error = 'Could not reach the host at $url';
      _onDone();
    }
  }

  void _onData(dynamic data) {
    if (data is! String) return;
    final ServerMessage message;
    try {
      message = ServerMessage.decode(data);
    } catch (_) {
      return;
    }
    switch (message) {
      case final Welcome m:
        code = m.code;
        playerId = m.playerId;
        gameId = m.gameId;
        _token = m.token;
        _retries = 0;
        status = ConnectionStatus.inRoom;
      case final RoomUpdate m:
        players = m.players;
        // The host switched games: the state below is the new game's.
        if (m.gameId != null) gameId = m.gameId;
        // Keys the host left out because we already have them.
        final previous = state;
        state = m.kept.isEmpty
            ? m.state
            : {
                ...m.state,
                for (final k in m.kept)
                  if (previous.containsKey(k)) k: previous[k],
              };
        final ms = m.timerMs;
        timerEndsAt =
            ms == null ? null : DateTime.now().add(Duration(milliseconds: ms));
      case final Relay m:
        final rules = games[gameId];
        if (rules == null) return;
        state = rules.applyStreamed(state, m.from, m.action);
      case final Reaction m:
        _reactions.add(m);
        return; // Nothing else changed; no need to rebuild.
      case final ErrorMessage m:
        error = m.reason;
        // A failed create/join (or a reconnect to an expired room) ends here.
        if (!inRoom) {
          _leaving = true;
          _token = null;
          _closeChannel();
          status = ConnectionStatus.closed;
        }
    }
    notifyListeners();
  }

  void _onDone({int? closeCode}) {
    _subscription = null;
    _channel = null;
    if (_leaving || status == ConnectionStatus.closed) return;

    if (closeCode == kickedCloseCode) {
      error = 'The host removed you from this game.';
      status = ConnectionStatus.closed;
      notifyListeners();
      return;
    }

    if (closeCode == seatTakenCloseCode) {
      // Another tab or device took this seat. Reconnecting would take it
      // back, and the two would keep pushing each other out.
      error = 'This game is open in another tab or on another device.';
      status = ConnectionStatus.closed;
      notifyListeners();
      return;
    }

    final canResume = code != null && _token != null && _retries < _maxRetries;
    if (!canResume) {
      status = ConnectionStatus.closed;
      notifyListeners();
      return;
    }
    status = ConnectionStatus.reconnecting;
    notifyListeners();
    final delay = Duration(milliseconds: min(500 * (1 << _retries), 8000));
    _retries++;
    Future.delayed(delay, () {
      if (_leaving) return;
      _open(JoinRoom(code: code!, name: _name, token: _token));
    });
  }

  Future<void> _closeChannel() async {
    final sub = _subscription;
    final channel = _channel;
    _subscription = null;
    _channel = null;
    await sub?.cancel();
    await channel?.sink.close();
  }
}
