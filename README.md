# Palette

ふだんの言葉で頼むと AI が小さなアプリ（ミニアプリ）を作り、保存して、アプリどうしをつなげて使える Flutter アプリです。

- **作る** — 「水を飲んだ回数を記録したい」のように頼むと、その場で動くアプリができます。続けて頼めば作り直します。
- **保存する** — アプリも、入力した記録も、端末に残ります。
- **つなぐ** — 「買ったもの」を家計簿の「支出」へ、のように、アプリの出力をほかのアプリの入力へ流せます。

## 動かす

```sh
flutter pub get
flutter run            # Android、iOS 16.4 以上
flutter run -d chrome  # クラウドの AI だけが使えます
flutter test
```

スマートフォン向けの最初のビルドでは、llama.cpp の本体が GitHub から自動で取得されます。

### iOS 版を TestFlight に送る

[EAS](https://expo.dev/eas) のクラウドでビルドします。Mac は要りません。

```sh
npx eas-cli@latest login
npx eas-cli@latest workflow:run .eas/workflows/ios.yml
```

バージョンは `pubspec.yaml` から、ビルド番号は EAS から取ります。launch.dev からのビルドは、Flutter 3.47 以降では使えない環境変数 `FLUTTER_BUILD_NAME` を設定するため失敗します。`package.json`、`app.json`、`eas.json` は EAS のためのファイルです。

## アプリを作る AI

設定で選びます。

### この端末の中で動く AI

[llamadart](https://pub.dev/packages/llamadart)（llama.cpp）で GGUF 形式のモデルを動かします。依頼の内容は端末の外に出ません。おすすめのモデルは `lib/src/llm/model_catalogue.dart` にあり、そのほかのモデルもアプリの中で Hugging Face から探して追加できます。モデルはアプリのキャッシュ領域に置くので、端末の空きが足りなくなると OS が消すことがあります。

おすすめのモデルは、同じ 6 件の依頼（水を飲んだ回数、持ち物、サイコロ、集中タイマー、家計簿とつなぐおやつ帳、体重）でアプリを作らせて選びました。

| モデル | 大きさ | 1 回で矛盾なく書けた設計図 | 1 件の時間（中央値） |
| --- | --- | --- | --- |
| Gemma 4 E2B | 3.1 GB | 6 / 6 | 29 秒 |
| Qwen3.5 4B | 2.7 GB | 4 / 6 | 48 秒 |
| Granite 4.2 3B | 2.2 GB | 4 / 6 | 33 秒 |
| Qwen3.5 0.8B | 0.5 GB | 4 / 6 | 11 秒 |
| Phi-4 mini | 2.5 GB | 3 / 6 | 55 秒 |
| Ministral 3 3B | 2.1 GB | 3 / 6 | 66 秒 |
| Qwen3.5 2B | 1.3 GB | 2 / 6 | 52 秒 |

4 スレッドの CPU で 1 回ずつ測った目安です。スマートフォンでの速さではありません。計測の途中で AI への説明を少し直したので、厳密な比較でもありません。「矛盾なく」は、存在しない名前などの間違いがないという意味で、内容が依頼どおりとは限りません。SmolLM3 3B、Sarashina2.2 3B、Llama 3.2 3B、LFM3 1.7B、TinySwallow 1.5B は 1 / 6 だったので、おすすめには入れていません。

### クラウドの AI

お持ちの API キーで使います。Claude、OpenAI、Gemini、OpenRouter、Groq、Mistral、DeepSeek、Grok のほか、OpenAI と同じ形式の API なら URL を入れてつなげます。キーは Keychain / Keystore で暗号化して保存します。使えるモデルの一覧は、そのつど各社から取得します。

## しくみ

```
依頼 → AI → 設計図（短い JSON）→ compileBlueprint → アプリの定義 → validateManifest → 動くアプリ
```

小さいモデルに画面の部品まで書かせると間違えるので、AI が書くのは**設計図**だけです。何を覚え、何を計算し、何を見せるかを決めます。部品の組み立て、ボタンの動き、連携の口は、プログラムが設計図から作ります。

端末内のモデルには llama.cpp の文法（GBNF）をかけ、設計図の形から外れた文字を書けないようにしています。存在しない名前を使うなど、文法で防げない間違いは 1 度だけ AI に直させ、それでも残った部分は省きます。

画面は [A2UI](https://pub.dev/packages/a2ui_flutter) の部品で描きます。Flutter の `genui` パッケージは a2ui_flutter に引き継がれたため、そちらを使っています。

| 場所 | 役割 |
| --- | --- |
| `lib/src/genui/` | AI への頼み方、設計図、計算式の読み取り、組み立て |
| `lib/src/llm/` | 端末内のモデルとクラウドの AI |
| `lib/src/runtime/` | ミニアプリの実行、保存、アプリどうしの連携 |
| `lib/src/ui/` | Palette の画面 |
| `assets/samples/samples.json` | サンプルの設計図。AI への手本も兼ねる |

### 連携

どのアプリにも、連携の口が自動で付きます。

- **できごと** — 記録を追加した、片づけた、時間になった。受け取る側は一覧に追加します。
- **値** — 計算の結果や入力した値。変わるたびに相手の値も変わります。

連携で届いた記録は、さらに先へは送りません。2 つのアプリを互いにつないでも、送り合いが続かないようにするためです。
