import 'package:shared_preferences/shared_preferences.dart';

/// Native (iPadOS / Android / Unit Tests) key-value store backed by SharedPreferences.
class PlatformKvStore {
  PlatformKvStore._();

  static Future<String?> getString(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  static Future<void> setString(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  static Future<void> remove(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
