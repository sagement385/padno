import 'dart:js_interop';
import 'package:shared_preferences/shared_preferences.dart';

@JS('window.__skyNoteIdbGet')
external JSPromise<JSString?>? _jsIdbGet(JSString key);

@JS('window.__skyNoteIdbSet')
external JSPromise<JSAny?>? _jsIdbSet(JSString key, JSString value);

@JS('window.__skyNoteIdbRemove')
external JSPromise<JSAny?>? _jsIdbRemove(JSString key);

/// Web / iPad Safari PWA large-capacity store backed by IndexedDB (`SkyNoteDB`),
/// breaking Safari's 5MB `localStorage` limit so 63p+ lecture PDFs and thousands of
/// Apple Pencil strokes persist reliably. Auto-migrates existing SharedPreferences data.
class PlatformKvStore {
  PlatformKvStore._();

  static Future<String?> getString(String key) async {
    try {
      final p = _jsIdbGet(key.toJS);
      if (p != null) {
        final val = await p.toDart;
        if (val != null) return val.toDart;
      }
    } catch (_) {}

    // Auto-migrate legacy SharedPreferences (localStorage) entry into IndexedDB
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(key);
      if (legacy != null && legacy.isNotEmpty) {
        await setString(key, legacy);
        return legacy;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> setString(String key, String value) async {
    try {
      final p = _jsIdbSet(key.toJS, value.toJS);
      if (p != null) {
        await p.toDart;
        return;
      }
    } catch (_) {}

    // Fallback if IndexedDB is disabled (e.g., strict private browsing)
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
    } catch (_) {}
  }

  static Future<void> remove(String key) async {
    try {
      final p = _jsIdbRemove(key.toJS);
      if (p != null) await p.toDart;
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
  }
}
