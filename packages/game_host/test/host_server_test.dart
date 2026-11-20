import 'dart:convert';
import 'dart:io';

import 'package:async/async.dart';
import 'package:game_core/game_core.dart';
import 'package:game_host/game_host.dart';
import 'package:test/test.dart';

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

  group('Sketch It', () {
    late HostServer quick;

    setUp(() async {
      quick = HostServer(
        port: 0,
        catalog: {
          'sketch': const SketchGame(
            turnTime: Duration(milliseconds: 300),
            words: ['Cat', 'Dog'],
          ),
        },
      );
      await quick.start(address: InternetAddress.loopbackIPv4);
    });

    tearDown(() => quick.stop());

    Future<(_Client, _Client)> pair() async {
      final url = 'ws://127.0.0.1:${quick.boundPort}/ws';
      final ana = _Client(await WebSocket.connect(url));
      ana.send(const CreateRoom(name: 'Ana', gameId: 'sketch'));
      final code = (await ana.next<Welcome>()).code;
      final ben = _Client(await WebSocket.connect(url));
      ben.send(JoinRoom(code: code, name: 'Ben'));
      await ben.next<Welcome>();
      ana.send(const SendAction({'type': 'start'}));
      await ana.next<RoomUpdate>((u) => u.state['phase'] == 'drawing');
      await ben.next<RoomUpdate>((u) => u.state['phase'] == 'drawing');
      return (ana, ben);
    }

    test('strokes are relayed to the guesser only', () async {
      final (ana, ben) = await pair();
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
      ana.send(const SendAction(draw));
      final relay = await ben.next<Relay>();
      expect(relay.from, 'p1');
      expect(relay.action, draw);
      // A full update afterwards carries the stroke too, and the drawer
      // never got its own stroke back as a relay.
      ben.send(const SendAction({'type': 'guess', 'text': 'cat'}));
      final update = await ana
          .next<RoomUpdate>((u) => (u.state['guesses'] as List).isNotEmpty);
      expect(update.state['strokes'], [
        {
          'c': 1,
          'w': 1,
          'p': [100, 100, 200, 200]
        },
      ]);
      await ana.close();
      await ben.close();
    });

    test('the host ends the turn when time runs out', () async {
      final (ana, ben) = await pair();
      final started = DateTime.now();
      final update =
          await ben.next<RoomUpdate>((u) => u.state['phase'] == 'reveal');
      expect(update.state['result'], 'timeout');
      expect(update.state['word'], isIn(['Cat', 'Dog']));
      expect(update.timerMs, isNull);
      expect(DateTime.now().difference(started).inMilliseconds, lessThan(2000));
      await ana.close();
      await ben.close();
    });

    test('updates carry the time left, and "correct" stops the timer',
        () async {
      final (ana, ben) = await pair();
      ben.send(const SendAction({'type': 'guess', 'text': 'dog'}));
      final update = await ana.next<RoomUpdate>(
          (u) => (u.state['guesses'] as List?)?.isNotEmpty ?? false);
      expect(update.timerMs, inInclusiveRange(1, 300));
      ana.send(const SendAction({'type': 'correct'}));
      final reveal =
          await ben.next<RoomUpdate>((u) => u.state['phase'] == 'reveal');
      expect(reveal.state['result'], 'correct');
      // Well past the old deadline: no stray timeout arrives.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      ana.send(const SendAction({'type': 'guess', 'text': 'x'})); // ignored
      final again = await ben.next<RoomUpdate>();
      expect(again.state['result'], 'correct');
      await ana.close();
      await ben.close();
    });
  });
}
