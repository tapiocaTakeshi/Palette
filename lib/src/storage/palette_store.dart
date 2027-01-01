import 'package:shared_preferences/shared_preferences.dart';

/// Where the workspace keeps its JSON documents.
abstract interface class PaletteStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

/// Keeps documents in the platform's preferences: on the device on Android
/// and iOS, and in the browser's local storage on the web.
class PreferencesStore implements PaletteStore {
  final SharedPreferencesAsync _preferences = SharedPreferencesAsync();

  @override
  Future<String?> read(String key) => _preferences.getString('palette.$key');

  @override
  Future<void> write(String key, String value) =>
      _preferences.setString('palette.$key', value);

  @override
  Future<void> remove(String key) => _preferences.remove('palette.$key');
}

/// Keeps documents in memory, for tests.
class MemoryStore implements PaletteStore {
  final Map<String, String> documents = {};

  @override
  Future<String?> read(String key) async => documents[key];

  @override
  Future<void> write(String key, String value) async => documents[key] = value;

  @override
  Future<void> remove(String key) async => documents.remove(key);
}
