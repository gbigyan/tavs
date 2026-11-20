import 'package:shared_preferences/shared_preferences.dart';

const _key = 'tavs.session';

Future<String?> readSession() async {
  try {
    return (await SharedPreferences.getInstance()).getString(_key);
  } catch (_) {
    return null;
  }
}

Future<void> writeSession(String value) async {
  try {
    await (await SharedPreferences.getInstance()).setString(_key, value);
  } catch (_) {}
}

Future<void> clearSession() async {
  try {
    await (await SharedPreferences.getInstance()).remove(_key);
  } catch (_) {}
}
