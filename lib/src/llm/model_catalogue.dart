import 'local_model.dart';

/// The models the app suggests. Each of them has built apps from the same
/// requests in a test; see README.md.
const List<LocalModel> modelCatalogue = [
  LocalModel(
    repo: 'unsloth/Qwen3.5-2B-GGUF',
    file: 'Qwen3.5-2B-Q4_K_M.gguf',
    name: 'Qwen3.5 2B',
    bytes: 1280835840,
    note: '軽くて速い。まず試すならこれ',
    license: 'Apache 2.0',
  ),
  LocalModel(
    repo: 'unsloth/gemma-4-E2B-it-GGUF',
    file: 'gemma-4-E2B-it-Q4_K_M.gguf',
    name: 'Gemma 4 E2B',
    bytes: 3106738272,
    note: '言われたことを正しく組み立てやすい',
    license: 'Apache 2.0',
  ),
];
