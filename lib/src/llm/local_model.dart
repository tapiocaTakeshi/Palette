/// A language model that runs on the device: one GGUF file on Hugging Face.
class LocalModel {
  const LocalModel({
    required this.repo,
    required this.file,
    required this.name,
    required this.bytes,
    this.note = '',
    this.license = '',
  });

  /// Reads what [toJson] wrote, or returns null if it is something else.
  static LocalModel? fromJson(Object? json) => switch (json) {
    {
      'repo': final String repo,
      'file': final String file,
      'name': final String name,
      'bytes': final int bytes,
    } =>
      LocalModel(
        repo: repo,
        file: file,
        name: name,
        bytes: bytes,
        license: switch (json['license']) {
          final String license => license,
          _ => '',
        },
      ),
    _ => null,
  };

  final String repo;

  /// The path of the file in [repo].
  final String file;
  final String name;
  final int bytes;

  /// What sets it apart, for the user.
  final String note;
  final String license;

  /// Names the model, also in the form llamadart reads.
  String get id => 'hf://$repo/$file';

  Uri get page => Uri.https('huggingface.co', repo);

  String get size => bytes < 1e9
      ? '${(bytes / 1e6).round()} MB'
      : '${(bytes / 1e9).toStringAsFixed(1)} GB';

  /// The memory a phone should have, in GB. The file is held in memory along
  /// with what the model works on, and the system needs its share.
  int get memory {
    final needed = bytes / 1e9 * 1.2 + 2.5;
    return const [
      4,
      6,
      8,
      12,
      16,
      24,
    ].firstWhere((size) => size >= needed, orElse: () => 32);
  }

  Map<String, Object?> toJson() => {
    'repo': repo,
    'file': file,
    'name': name,
    'bytes': bytes,
    'license': license,
  };
}
