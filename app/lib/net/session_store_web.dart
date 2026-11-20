import 'package:web/web.dart' as web;

const _key = 'tavs.session';

Future<String?> readSession() async {
  try {
    return web.window.sessionStorage.getItem(_key);
  } catch (_) {
    return null; // Storage blocked: start fresh.
  }
}

Future<void> writeSession(String value) async {
  try {
    web.window.sessionStorage.setItem(_key, value);
  } catch (_) {}
}

Future<void> clearSession() async {
  try {
    web.window.sessionStorage.removeItem(_key);
  } catch (_) {}
}
