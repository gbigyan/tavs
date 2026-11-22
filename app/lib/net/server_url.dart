import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Overrides the WebSocket URL at build time, e.g.
/// `flutter run -d chrome --dart-define=TAVS_SERVER=wss://tavs.app/ws`.
const _override = String.fromEnvironment('TAVS_SERVER');

/// Where the browser finds the game server.
///
/// In a release web build the page is served by the game server itself, so
/// the socket lives on the same origin (wss:// when the page is https://).
/// In `flutter run -d chrome` the page comes from Flutter's dev server, so
/// the game server is assumed to be on port 8080 of the same machine.
Uri webServerUrl() {
  if (_override.isNotEmpty) return Uri.parse(_override);
  final page = Uri.base;
  if (kDebugMode) return Uri.parse('ws://${page.host}:8080/ws');
  return Uri(
    scheme: page.scheme == 'https' ? 'wss' : 'ws',
    host: page.host,
    port: page.hasPort ? page.port : null,
    path: '/ws',
  );
}

/// Room code from an invite link such as `https://tavs.app/?room=QXRT`.
String? inviteCodeFromLink() {
  if (!kIsWeb) return null;
  final code = Uri.base.queryParameters['room']?.trim().toUpperCase();
  return code != null && code.length == 4 ? code : null;
}

/// Game id from an invite link such as `https://tavs.app/?room=QXRT&game=sketch`.
String? inviteGameFromLink() =>
    kIsWeb ? Uri.base.queryParameters['game'] : null;

/// The link to send a partner so they land on the join form.
String inviteLink(String code, {String? gameId}) => Uri.base.replace(
      path: '/',
      queryParameters: {'room': code, if (gameId != null) 'game': gameId},
    ).toString();

/// Asks the game server whether room [code] still exists, and which game
/// it plays. Null when the server cannot be asked (offline, too many wrong
/// codes): callers should then just try to join as usual.
Future<({bool exists, String? gameId})?> lookupRoom(String code) async {
  final ws = webServerUrl();
  final url = ws.replace(
    scheme: ws.scheme == 'wss' ? 'https' : 'http',
    path: '/api/rooms/${Uri.encodeComponent(code)}',
  );
  try {
    final response = await http.get(url).timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) return null;
    final json = jsonDecode(response.body) as Map;
    return (exists: json['exists'] == true, gameId: json['gameId'] as String?);
  } catch (_) {
    return null;
  }
}
