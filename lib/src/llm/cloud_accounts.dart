import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../storage/palette_store.dart';
import 'cloud_provider.dart';

/// The services the user has an API key for, and the one that builds the
/// apps, if it is not a model on the device.
///
/// The keys are kept in the Keychain on iOS and encrypted with a Keystore key
/// on Android, apart from everything else the app stores.
class CloudAccounts extends ChangeNotifier {
  CloudAccounts(this._store, [this._secrets = const FlutterSecureStorage()]);

  final PaletteStore _store;
  final FlutterSecureStorage _secrets;

  final Map<CloudProvider, CloudAccount> _accounts = {};
  CloudProvider? _selected;

  static const _document = 'cloud';

  CloudAccount? operator [](CloudProvider provider) => _accounts[provider];

  /// The account that builds the apps, or null to do it on the device.
  CloudAccount? get selected => _accounts[_selected];

  Future<void> load() async {
    try {
      final json = jsonDecode(await _store.read(_document) ?? '{}');
      if (json is! Map<String, Object?>) return;
      for (final provider in CloudProvider.values) {
        if (json[provider.name] case {
          'model': final String model,
          'baseUrl': final String baseUrl,
        }) {
          final apiKey = await _secrets.read(key: _secret(provider));
          if (apiKey == null) continue;
          _accounts[provider] = CloudAccount(
            provider: provider,
            apiKey: apiKey,
            model: model,
            baseUrl: baseUrl,
          );
        }
      }
      _selected = CloudProvider.values.asNameMap()[json['selected']];
    } on Object catch (error) {
      // The keystore can be unreadable, for example after a restore to a new
      // device. The user enters the keys again.
      debugPrint('The cloud accounts cannot be read: $error');
    }
    notifyListeners();
  }

  static String _secret(CloudProvider provider) => 'cloud.${provider.name}';

  Future<void> _save() => _store.write(
    _document,
    jsonEncode({
      'selected': selected?.provider.name,
      for (final account in _accounts.values)
        account.provider.name: {
          'model': account.model,
          'baseUrl': account.baseUrl,
        },
    }),
  );

  /// Uses [provider] from now on, or a model on the device if it is null.
  void select(CloudProvider? provider) {
    _selected = provider;
    notifyListeners();
    unawaited(_save());
  }

  /// Keeps [account] and uses it from now on.
  Future<void> put(CloudAccount account) async {
    await _secrets.write(key: _secret(account.provider), value: account.apiKey);
    _accounts[account.provider] = account;
    _selected = account.provider;
    notifyListeners();
    await _save();
  }

  Future<void> remove(CloudProvider provider) async {
    await _secrets.delete(key: _secret(provider));
    _accounts.remove(provider);
    notifyListeners();
    await _save();
  }
}
