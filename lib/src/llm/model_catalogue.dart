import 'local_model.dart';

/// The models the app suggests, the most reliable first. They were chosen by
/// having each build apps from the same requests; README.md has the results.
const List<LocalModel> modelCatalogue = [
  LocalModel(
    repo: 'unsloth/gemma-4-E2B-it-GGUF',
    file: 'gemma-4-E2B-it-Q4_K_M.gguf',
    name: 'Gemma 4 E2B',
    bytes: 3106738272,
    note: 'いちばん確実。迷ったらこれ',
    license: 'Apache 2.0',
  ),
  LocalModel(
    repo: 'unsloth/Qwen3.5-4B-GGUF',
    file: 'Qwen3.5-4B-Q4_K_M.gguf',
    name: 'Qwen3.5 4B',
    bytes: 2740937888,
    note: '凝った画面を作る。時間は長め',
    license: 'Apache 2.0',
  ),
  LocalModel(
    repo: 'unsloth/Qwen3.5-2B-GGUF',
    file: 'Qwen3.5-2B-Q4_K_M.gguf',
    name: 'Qwen3.5 2B',
    bytes: 1280835840,
    note: '小さめ。簡単なアプリ向け',
    license: 'Apache 2.0',
  ),
  LocalModel(
    repo: 'unsloth/Qwen3.5-0.8B-GGUF',
    file: 'Qwen3.5-0.8B-Q4_K_M.gguf',
    name: 'Qwen3.5 0.8B',
    bytes: 532517120,
    note: 'いちばん小さくて速い。間違いは多め',
    license: 'Apache 2.0',
  ),
  LocalModel(
    repo: 'ibm-granite/granite-4.2-3b-GGUF',
    file: 'granite-4.2-3b-Q4_K_M.gguf',
    name: 'Granite 4.2 3B',
    bytes: 2244011552,
    note: 'IBM のモデル。内容が頼みとずれることがある',
    license: 'Apache 2.0',
  ),
  LocalModel(
    repo: 'unsloth/Phi-4-mini-instruct-GGUF',
    file: 'Phi-4-mini-instruct-Q4_K_M.gguf',
    name: 'Phi-4 mini',
    bytes: 2491874272,
    note: 'Microsoft のモデル。画面は簡素になりやすい',
    license: 'MIT',
  ),
  LocalModel(
    repo: 'unsloth/Ministral-3-3B-Instruct-2512-GGUF',
    file: 'Ministral-3-3B-Instruct-2512-Q4_K_M.gguf',
    name: 'Ministral 3 3B',
    bytes: 2146497824,
    note: 'Mistral のモデル。余計な部品が混ざりやすい',
    license: 'Apache 2.0',
  ),
];
