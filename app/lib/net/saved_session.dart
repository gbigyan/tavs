import 'dart:convert';

import 'session_store.dart' as store;

/// The seat you hold, kept so a page refresh or app restart can take the
/// same seat back. See session_store.dart for where it is stored.
class SavedSession {
  const SavedSession({
    required this.url,
    required this.code,
    required this.name,
    required this.token,
  });

  final String url;
  final String code;
  final String name;
  final String token;

  static Future<SavedSession?> load() async {
    final raw = await store.readSession();
    if (raw == null) return null;
    try {
      final json = Map<String, Object?>.from(jsonDecode(raw) as Map);
      return SavedSession(
        url: json['url'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        token: json['token'] as String,
      );
    } catch (_) {
      return null; // An old or damaged entry: start fresh.
    }
  }

  Future<void> save() => store.writeSession(
        jsonEncode({'url': url, 'code': code, 'name': name, 'token': token}),
      );

  static Future<void> clear() => store.clearSession();
}
