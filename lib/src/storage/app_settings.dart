import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The Claude models the user can choose from, by id.
const Map<String, String> builderModels = {
  'claude-opus-5-6': 'Claude Opus 5.6（おすすめ）',
  'claude-sonnet-5-6': 'Claude Sonnet 5.6（低コスト）',
  'claude-haiku-5-5': 'Claude Haiku 5.5（最も低コスト）',
};

/// The user's API key and choice of model.
///
/// The key is kept in the Keychain on iOS and encrypted with a Keystore key
/// on Android.
class AppSettings extends ChangeNotifier {
  AppSettings([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  static const _keyName = 'anthropic_api_key';
  static const _modelName = 'model';

  String _apiKey = '';
  String _model = builderModels.keys.first;

  String get apiKey => _apiKey;
  String get model => _model;
  bool get hasApiKey => _apiKey.isNotEmpty;

  Future<void> load() async {
    try {
      _apiKey = await _storage.read(key: _keyName) ?? '';
      final model = await _storage.read(key: _modelName);
      if (builderModels.containsKey(model)) _model = model!;
    } on Object catch (error) {
      // The keystore can be unreadable, for example after a restore to a new
      // device. The user enters the key again.
      debugPrint('Settings cannot be read: $error');
    }
    notifyListeners();
  }

  Future<void> save({required String apiKey, required String model}) async {
    _apiKey = apiKey.trim();
    _model = model;
    notifyListeners();
    await _storage.write(key: _modelName, value: model);
    if (_apiKey.isEmpty) {
      await _storage.delete(key: _keyName);
    } else {
      await _storage.write(key: _keyName, value: _apiKey);
    }
  }
}
