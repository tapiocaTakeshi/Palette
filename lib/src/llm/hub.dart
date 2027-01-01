import 'dart:convert';

import 'package:http/http.dart' as http;

import 'local_model.dart';

/// Hugging Face could not be asked. [message] is worded for the user.
class HubException implements Exception {
  const HubException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Finds models on Hugging Face. What the user searches for is all it sends.
class Hub {
  Hub([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  /// The names of the most popular repositories with GGUF files for [query].
  Future<List<String>> search(String query) async {
    final json = await _get('/api/models', {
      'search': query,
      'filter': 'gguf',
      'sort': 'downloads',
      'direction': '-1',
      'limit': '20',
    });
    return [
      for (final item in json is List ? json : const [])
        if (item case {'id': final String id}) id,
    ];
  }

  /// The models in [repo], from small to large. Files that are only part of a
  /// model, and the ones that go with a model to read images, are left out.
  Future<List<LocalModel>> files(String repo) async {
    final json = await _get('/api/models/$repo', {'blobs': 'true'});
    if (json is! Map) return const [];
    if (json['gated'] case final gated? when gated != false) {
      throw const HubException('このモデルは、配布元の許可がないとダウンロードできません。');
    }
    final license = switch (json['cardData']) {
      {'license': final String license} => license,
      _ => '',
    };
    final files = [
      for (final item in switch (json['siblings']) {
        final List<Object?> files => files,
        _ => const <Object?>[],
      })
        if (item case {'rfilename': final String file, 'size': final int size})
          if (_isModel(file))
            LocalModel(
              repo: repo,
              file: file,
              name: file.split('/').last.replaceFirst(_extension, ''),
              bytes: size,
              license: license,
            ),
    ];
    return files..sort((a, b) => a.bytes.compareTo(b.bytes));
  }

  static final _extension = RegExp(r'\.gguf$', caseSensitive: false);
  static final _other = RegExp(
    r'mmproj|imatrix|^mtp|/mtp|-\d{5}-of-\d{5}',
    caseSensitive: false,
  );

  static bool _isModel(String file) =>
      _extension.hasMatch(file) && !_other.hasMatch(file);

  Future<Object?> _get(String path, Map<String, String> query) async {
    final http.Response response;
    try {
      response = await _client
          .get(Uri.https('huggingface.co', path, query))
          .timeout(const Duration(seconds: 20));
    } on Exception {
      throw const HubException('Hugging Face につながりませんでした。通信を確かめてください。');
    }
    if (response.statusCode != 200) {
      throw HubException('Hugging Face から取得できませんでした（${response.statusCode}）。');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const HubException('Hugging Face の応答を読めませんでした。');
    }
  }

  void close() => _client.close();
}
