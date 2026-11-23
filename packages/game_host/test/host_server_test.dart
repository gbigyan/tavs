import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:async/async.dart';
import 'package:game_core/game_core.dart';
import 'package:game_host/game_host.dart';
import 'package:test/test.dart';

/// Records the time left the host stamped on each action.
class _ProbeGame extends GameRules {
  const _ProbeGame();

  @override
  String get id => 'probe';
  @override
  String get displayName => 'Probe';
  @override
  int get minPlayers => 1;
  @override
  int get maxPlayers => 2;

  @override
  Map<String, Object?> initialState(List<String> playerIds, Random random) =>
      {'seen': null};

  @override
  Map<String, Object?> apply(
    Map<String, Object?> state,
    String playerId,
    Map<String, Object?> action,
    Random random,
  ) =>
      {'seen': action[timerLeftKey] ?? 'none'};

  @override
  GameTimer? timer(Map<String, Object?> state) => const GameTimer(
        key: 'only',
        after: Duration(seconds: 30),
        action: {'type': 'tick'},
      );
}

class _Client {
  _Client(this.socket)
      : messages = StreamQueue(socket.cast<String>().map(ServerMessage.decode));

  final WebSocket socket;
  final StreamQueue<ServerMessage> messages;

  void send(ClientMessage m) => socket.add(m.encode());

  /// Skips messages until one of type [T] matches [where].
  Future<T> next<T extends ServerMessage>([bool Function(T)? where]) async {
    while (true) {
      final m = await messages.next;
      if (m is T && (where == null || where(m))) return m;
    }
  }

  Future<void> close() => socket.close();
}

void main() {
  late HostServer server;

  setUp(() async {
    server = HostServer(port: 0, roomCapacity: 2);
    await server.start(address: InternetAddress.loopbackIPv4);
  });

  tearDown(() => server.stop());

  Future<_Client> connect() async =>
      _Client(await WebSocket.connect('ws://127.0.0.1:${server.boundPort}/ws'));

  test('two players see the same state', () async {
    final ana = await connect();
    ana.send(const CreateRoom(name: 'Ana', gameId: 'counter'));
    final welcome = await ana.next<Welcome>();

    final ben = await connect();
    ben.send(JoinRoom(code: welcome.code.toLowerCase(), name: 'Ben'));
    await ben.next<Welcome>();
    final joined = await ben.next<RoomUpdate>();
    expect(joined.players.map((p) => p.name), ['Ana', 'Ben']);

    ben.send(const SendAction({'type': 'increment'}));
    for (final c in [ana, ben]) {
      final u = await c.next<RoomUpdate>((u) => u.state['count'] == 1);
      expect(u.state['lastBy'], 'p2');
    }

    await ana.close();
    await ben.close();
  });

  test('rejects a third player when full', () async {
    final a = await connect();
    a.send(const CreateRoom(name: 'A', gameId: 'counter'));
    final code = (await a.next<Welcome>()).code;
    final b = await connect();
    b.send(JoinRoom(code: code, name: 'B'));
    await b.next<Welcome>();

    final c = await connect();
    c.send(JoinRoom(code: code, name: 'C'));
    expect((await c.next<ErrorMessage>()).reason, 'Room is full');

    await a.close();
    await b.close();
    await c.close();
  });

  test('reconnecting with the token reclaims the seat', () async {
    final a = await connect();
    a.send(const CreateRoom(name: 'Ana', gameId: 'counter'));
    final first = await a.next<Welcome>();
    a.send(const SendAction({'type': 'increment'}));
    await a.next<RoomUpdate>((u) => u.state['count'] == 1);
    await a.close();

    final again = await connect();
    again.send(JoinRoom(code: first.code, name: 'Ana', token: first.token));
    final second = await again.next<Welcome>();
    expect(second.playerId, first.playerId);
    final u = await again.next<RoomUpdate>();
    expect(u.state['count'], 1);
    expect(u.players, hasLength(1));
    await again.close();
  });

  test('unknown room code is an error', () async {
    final a = await connect();
    a.send(const JoinRoom(code: 'ZZZZ', name: 'A'));
    expect((await a.next<ErrorMessage>()).reason, 'Room not found');
    await a.close();
  });

  test('In Sync hides a partner\'s answer until both answer', () async {
    final ana = await connect();
    ana.send(const CreateRoom(name: 'Ana', gameId: 'in_sync'));
    final code = (await ana.next<Welcome>()).code;
    final ben = await connect();
    ben.send(JoinRoom(code: code, name: 'Ben'));
    await ben.next<Welcome>();

    ana.send(const SendAction({'type': 'start'}));
    await ben.next<RoomUpdate>((u) => u.state['phase'] == 'question');

    ana.send(const SendAction({'type': 'answer', 'choice': 0}));
    final seen = await ben.next<RoomUpdate>(
        (u) => (u.state['answered'] as List?)?.contains('p1') ?? false);
    expect(seen.state['answers'], isEmpty);

    ben.send(const SendAction({'type': 'answer', 'choice': 0}));
    final revealed =
        await ana.next<RoomUpdate>((u) => u.state['phase'] == 'reveal');
    expect(revealed.state['answers'], {'p1': 0, 'p2': 0});

    await ana.close();
    await ben.close();
  });

  group('web root', () {
    late Directory dir;
    late HostServer web;
    final http = HttpClient();

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('tavs_web');
      await File('${dir.path}/index.html').writeAsString('<p>home</p>');
      await File('${dir.path}/main.dart.js').writeAsString('main()');
      web = HostServer(port: 0, webRoot: dir.path);
      await web.start(address: InternetAddress.loopbackIPv4);
    });

    tearDown(() async {
      await web.stop();
      await dir.delete(recursive: true);
    });

    Future<(int, String, String?)> get(String path) async {
      final req = await http
          .getUrl(Uri.parse('http://127.0.0.1:${web.boundPort}$path'));
      final res = await req.close();
      final body = await res.transform(const SystemEncoding().decoder).join();
      return (res.statusCode, body, res.headers.contentType?.mimeType);
    }

    test('serves files, index and app routes', () async {
      expect(await get('/'), (200, '<p>home</p>', 'text/html'));
      expect(await get('/main.dart.js'), (200, 'main()', 'text/javascript'));
      expect((await get('/join/ABCD')).$2, '<p>home</p>');
      expect((await get('/missing.png')).$1, 404);
    });

    test('refuses to leave the web folder', () async {
      expect((await get('/..%2F..%2Fetc%2Fpasswd')).$1, 400);
      // Clients normalize "/../" away, so send the raw request line.
      final raw = await Socket.connect('127.0.0.1', web.boundPort);
      raw.write('GET /../../etc/passwd HTTP/1.1\r\nHost: x\r\n'
          'Connection: close\r\n\r\n');
      final reply = await utf8.decoder.bind(raw).join();
      expect(reply, isNot(contains('root:')));
      expect(reply, contains('<p>home</p>'));
    });
  });

  group('limits', () {
    late HostServer limited;

    setUp(() async {
      limited = HostServer(
        port: 0,
        maxRooms: 1,
        maxFailedJoinsPerIp: 2,
        maxMessageBytes: 200,
      );
      await limited.start(address: InternetAddress.loopbackIPv4);
    });

    tearDown(() => limited.stop());

    Future<_Client> connectLimited() async => _Client(
        await WebSocket.connect('ws://127.0.0.1:${limited.boundPort}/ws'));

    test('refuses new rooms when full', () async {
      final a = await connectLimited();
      a.send(const CreateRoom(name: 'A', gameId: 'in_sync'));
      await a.next<Welcome>();
      final b = await connectLimited();
      b.send(const CreateRoom(name: 'B', gameId: 'in_sync'));
      expect((await b.next<ErrorMessage>()).reason, contains('busy'));
      await a.close();
      await b.close();
    });

    test('stops guessing room codes after too many misses', () async {
      final a = await connectLimited();
      for (final code in ['AAAA', 'BBBB']) {
        a.send(JoinRoom(code: code, name: 'A'));
        expect((await a.next<ErrorMessage>()).reason, 'Room not found');
      }
      // Even a fresh connection from the same address is refused.
      final b = await connectLimited();
      b.send(const JoinRoom(code: 'CCCC', name: 'B'));
      expect((await b.next<ErrorMessage>()).reason, contains('Too many'));
      await a.close();
      await b.close();
    });

    test('closes a connection that sends an oversized message', () async {
      final socket =
          await WebSocket.connect('ws://127.0.0.1:${limited.boundPort}/ws');
      socket.add('{"type":"create","name":"${'x' * 500}","gameId":"in_sync"}');
      await socket.drain<void>();
      expect(socket.closeCode, WebSocketStatus.messageTooBig);
    });
  });

  test('a second connection to the same seat closes the first', () async {
    final first = await connect();
    first.send(const CreateRoom(name: 'Ana', gameId: 'in_sync'));
    final welcome = await first.next<Welcome>();

    final second = await connect();
    second
        .send(JoinRoom(code: welcome.code, name: 'Ana', token: welcome.token));
    await second.next<Welcome>();

    await first.messages.rest.drain<void>();
    expect(first.socket.closeCode, seatTakenCloseCode);
    await second.close();
  });

  test('the room lookup says whether a code is live, and for which game',
      () async {
    final ana = await connect();
    ana.send(const CreateRoom(name: 'Ana', gameId: 'counter'));
    final code = (await ana.next<Welcome>()).code;
    final http = HttpClient();
    Future<String> get(String c) async {
      final req =
          await http.get('127.0.0.1', server.boundPort, '/api/rooms/$c');
      final res = await req.close();
      return res.transform(utf8.decoder).join();
    }

    expect(await get(code.toLowerCase()), '{"exists":true,"gameId":"counter"}');
    expect(await get('ZZZZ'), '{"exists":false}');
    http.close();
    await ana.close();
  });

  test('web pages are cross-origin isolated for the fast renderer', () async {
    final dir = await Directory.systemTemp.createTemp('tavs_web');
    File('${dir.path}/index.html').writeAsStringSync('<html></html>');
    final web = HostServer(port: 0, webRoot: dir.path);
    await web.start(address: InternetAddress.loopbackIPv4);
    final http = HttpClient();
    final res = await (await http.get('127.0.0.1', web.boundPort, '/')).close();
    expect(res.headers.value('cross-origin-opener-policy'), 'same-origin');
    expect(res.headers.value('cross-origin-embedder-policy'), 'credentialless');
    await res.drain<void>();
    http.close();
    await web.stop();
    await dir.delete(recursive: true);
  });

  group('rejoining by name', () {
    test('a dropped player gets their seat back by name', () async {
      final ana = await connect();
      ana.send(const CreateRoom(name: 'Ana', gameId: 'counter'));
      final code = (await ana.next<Welcome>()).code;
      var ben = await connect();
      ben.send(JoinRoom(code: code, name: 'Ben'));
      final first = await ben.next<Welcome>();
      await ben.close();
      await ana.next<RoomUpdate>(
          (u) => u.players.any((p) => p.name == 'Ben' && !p.connected));

      // New device, no token, same name (different case and spacing).
      ben = await connect();
      ben.send(JoinRoom(code: code, name: ' ben '));
      final again = await ben.next<Welcome>();
      expect(again.playerId, first.playerId);
      expect(again.token, first.token);
      final u = await ana
          .next<RoomUpdate>((u) => u.players.every((p) => p.connected));
      expect(u.players.map((p) => p.name), ['Ana', 'Ben']);
      await ana.close();
      await ben.close();
    });

    test('a name that is still connected is refused', () async {
      final ana = await connect();
      ana.send(const CreateRoom(name: 'Ana', gameId: 'counter'));
      final code = (await ana.next<Welcome>()).code;
      final imposter = await connect();
      imposter.send(JoinRoom(code: code, name: 'ANA'));
      final error = await imposter.next<ErrorMessage>();
      expect(error.reason, contains('already playing'));
      await ana.close();
      await imposter.close();
    });
  });

  group('switching games', () {
    Future<(_Client, _Client)> pair() async {
      final ana = await connect();
      ana.send(const CreateRoom(name: 'Ana', gameId: 'counter'));
      final w = await ana.next<Welcome>();
      final ben = await connect();
      ben.send(JoinRoom(code: w.code, name: 'Ben'));
      await ben.next<Welcome>();
      await ana.next<RoomUpdate>((u) => u.players.length == 2);
      return (ana, ben);
    }

    test('the host moves everyone to another game', () async {
      final (ana, ben) = await pair();
      ana.send(const SwitchGame('bagh_chal'));
      for (final c in [ana, ben]) {
        final u = await c.next<RoomUpdate>((u) => u.gameId == 'bagh_chal');
        expect(u.state['phase'], 'lobby');
        expect(u.state['players'], ['p1', 'p2']);
        expect(u.players.map((p) => p.name), ['Ana', 'Ben']);
      }
      await ana.close();
      await ben.close();
    });

    test('restarting the same game starts it over', () async {
      final (ana, ben) = await pair();
      ben.send(const SendAction({'type': 'increment'}));
      await ana.next<RoomUpdate>((u) => u.state['count'] == 1);
      ana.send(const SwitchGame('counter'));
      final u = await ana.next<RoomUpdate>((u) => u.state['count'] == 0);
      expect(u.gameId, 'counter');
      await ana.close();
      await ben.close();
    });

    test('only the host can, and only to a known game', () async {
      final (ana, ben) = await pair();
      ben.send(const SwitchGame('bagh_chal'));
      expect((await ben.next<ErrorMessage>()).reason, contains('host'));
      ana.send(const SwitchGame('nope'));
      expect((await ana.next<ErrorMessage>()).reason, contains('Unknown'));
      await ana.close();
      await ben.close();
    });
  });

  test('reactions reach everyone, but not too fast', () async {
    final ana = await connect();
    ana.send(const CreateRoom(name: 'Ana', gameId: 'counter'));
    final w = await ana.next<Welcome>();
    final ben = await connect();
    ben.send(JoinRoom(code: w.code, name: 'Ben'));
    await ben.next<Welcome>();

    ben.send(const React('😂'));
    ben.send(const React('🔥')); // Too soon after the first: dropped.
    ben.send(const React('🍕')); // Not on the list: dropped.
    for (final c in [ana, ben]) {
      final r = await c.next<Reaction>();
      expect(r.from, 'p2');
      expect(r.emoji, '😂');
    }
    await Future<void>.delayed(HostServer.reactionGap);
    ben.send(const React('👏'));
    expect((await ana.next<Reaction>()).emoji, '👏');
    await ana.close();
    await ben.close();
  });

  group('kicking', () {
    Future<(_Client, _Client, String)> twoPlayers() async {
      final ana = await connect();
      ana.send(const CreateRoom(name: 'Ana', gameId: 'counter'));
      final code = (await ana.next<Welcome>()).code;
      final ben = await connect();
      ben.send(JoinRoom(code: code, name: 'Ben'));
      await ben.next<Welcome>();
      await ana.next<RoomUpdate>((u) => u.players.length == 2);
      return (ana, ben, code);
    }

    test('only the host can remove someone', () async {
      final (ana, ben, _) = await twoPlayers();
      ben.send(const KickPlayer('p1'));
      expect(
          (await ben.next<ErrorMessage>()).reason, contains('Only the host'));
      await ana.close();
      await ben.close();
    });

    test('a removed player is closed out and cannot come back', () async {
      final (ana, ben, code) = await twoPlayers();
      final ticket = (await ben.next<RoomUpdate>());
      expect(ticket.players, hasLength(2));
      ana.send(const KickPlayer('p2'));
      final u = await ana.next<RoomUpdate>((u) => u.players.length == 1);
      expect(u.players.single.name, 'Ana');
      await ben.messages.rest.drain<void>();
      expect(ben.socket.closeCode, kickedCloseCode);

      // Not by name...
      final back = await connect();
      back.send(JoinRoom(code: code, name: 'Ben'));
      expect((await back.next<ErrorMessage>()).reason, contains('removed'));
      await ana.close();
      await back.close();
    });
  });

  test('the host stamps the time left on actions, overruling clients',
      () async {
    final probe = HostServer(port: 0, catalog: {'probe': const _ProbeGame()});
    await probe.start(address: InternetAddress.loopbackIPv4);
    final c = _Client(
        await WebSocket.connect('ws://127.0.0.1:${probe.boundPort}/ws'));
    c.send(const CreateRoom(name: 'A', gameId: 'probe'));
    await c.next<Welcome>();
    c.send(const SendAction({'type': 'x', timerLeftKey: 999999}));
    final u = await c.next<RoomUpdate>((u) => u.state['seen'] != null);
    expect(u.state['seen'], inInclusiveRange(29000, 30000));
    await c.close();
    await probe.stop();
  });

  group('Sketch It', () {
    late HostServer quick;

    setUp(() async {
      quick = HostServer(
        port: 0,
        catalog: {
          'sketch': const SketchGame(
            turnTime: Duration(milliseconds: 400),
            revealTime: Duration(milliseconds: 300),
            words: ['Cat', 'Dog'],
          ),
        },
      );
      await quick.start(address: InternetAddress.loopbackIPv4);
    });

    tearDown(() => quick.stop());

    Future<List<_Client>> group(int count) async {
      final url = 'ws://127.0.0.1:${quick.boundPort}/ws';
      final first = _Client(await WebSocket.connect(url));
      first.send(const CreateRoom(name: 'P1', gameId: 'sketch'));
      final code = (await first.next<Welcome>()).code;
      final all = [first];
      for (var i = 2; i <= count; i++) {
        final c = _Client(await WebSocket.connect(url));
        c.send(JoinRoom(code: code, name: 'P$i'));
        await c.next<Welcome>();
        all.add(c);
      }
      first.send(const SendAction({'type': 'start', 'turnsEach': 1}));
      for (final c in all) {
        await c.next<RoomUpdate>((u) => u.state['phase'] == 'drawing');
      }
      return all;
    }

    Future<void> closeAll(List<_Client> clients) async {
      for (final c in clients) {
        await c.close();
      }
    }

    test('three players join; strokes reach both guessers only', () async {
      final players = await group(3);
      final [drawer, g1, g2] = players;
      const draw = {
        'type': 'draw',
        's': [
          {
            'i': 0,
            'c': 1,
            'w': 1,
            'p': [100, 100, 200, 200]
          },
        ],
      };
      drawer.send(const SendAction(draw));
      for (final g in [g1, g2]) {
        final relay = await g.next<Relay>();
        expect(relay.from, 'p1');
        expect(relay.action, draw);
      }
      // Not one of the words, so it cannot end the turn as a typed answer.
      g1.send(const SendAction({'type': 'guess', 'text': 'a cow?'}));
      final update = await drawer
          .next<RoomUpdate>((u) => (u.state['guesses'] as List).isNotEmpty);
      expect(update.state['strokes'], [
        {
          'c': 1,
          'w': 1,
          'p': [100, 100, 200, 200]
        },
      ]);
      // The guessers already have the drawing from the relay, so the full
      // update leaves it out and tells them to keep their copy.
      final light = await g2
          .next<RoomUpdate>((u) => (u.state['guesses'] as List).isNotEmpty);
      expect(light.state.containsKey('strokes'), isFalse);
      expect(light.kept, ['strokes']);
      await closeAll(players);
    });

    test('the drawer marks who got it; both score', () async {
      final players = await group(2);
      final [drawer, guesser] = players;
      // A client claiming the full clock is overruled by the host's.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      drawer.send(const SendAction(
          {'type': 'correct', 'by': 'p2', timerLeftKey: 999999}));
      final reveal =
          await guesser.next<RoomUpdate>((u) => u.state['phase'] == 'reveal');
      expect(reveal.state['winner'], 'p2');
      // Within the first 15 seconds: full points.
      expect(reveal.state['points'], 10);
      expect((reveal.state['scores'] as Map)['p1'], 5); // Half, rounded up.
      expect(reveal.timerMs, inInclusiveRange(1, 300));
      await closeAll(players);
    });

    test('a new word restarts the clock everyone sees', () async {
      final players = await group(2);
      final [drawer, guesser] = players;
      await Future<void>.delayed(const Duration(milliseconds: 250));
      drawer.send(const SendAction({'type': 'skip'}));
      final u = await guesser.next<RoomUpdate>((u) => u.state['skips'] == 1);
      // 400ms turn, 250ms gone before the swap: a fresh clock is back near
      // the full 400ms, not at about 150ms.
      expect(u.timerMs, greaterThan(300));
      await closeAll(players);
    });

    test('time runs out, then the reveal moves on by itself', () async {
      final players = await group(2);
      final guesser = players[1];
      final reveal =
          await guesser.next<RoomUpdate>((u) => u.state['phase'] == 'reveal');
      expect(reveal.state['result'], 'timeout');
      expect(reveal.state['word'], isIn(['Cat', 'Dog']));
      final next = await guesser.next<RoomUpdate>(
          (u) => u.state['phase'] == 'drawing' || u.state['phase'] == 'done');
      expect(next.state['drawer'], 'p2');
      await closeAll(players);
    });
  });
}
