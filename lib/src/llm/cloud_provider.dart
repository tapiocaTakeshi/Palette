/// How a service is talked to.
enum CloudProtocol { anthropic, openAi }

/// A service that runs models for the owner of an API key.
///
/// Which models there are changes all the time, so they are not listed here:
/// the service is asked.
enum CloudProvider {
  anthropic(
    'Claude（Anthropic）',
    'https://api.anthropic.com/v1',
    'platform.claude.com',
    protocol: CloudProtocol.anthropic,
    defaultModel: 'claude-opus-5-6',
  ),
  openAi('OpenAI', 'https://api.openai.com/v1', 'platform.openai.com'),
  gemini(
    'Gemini（Google）',
    'https://generativelanguage.googleapis.com/v1beta/openai',
    'aistudio.google.com',
  ),
  openRouter('OpenRouter', 'https://openrouter.ai/api/v1', 'openrouter.ai'),
  groq('Groq', 'https://api.groq.com/openai/v1', 'console.groq.com'),
  mistral('Mistral', 'https://api.mistral.ai/v1', 'console.mistral.ai'),
  deepSeek('DeepSeek', 'https://api.deepseek.com/v1', 'platform.deepseek.com'),
  xAi('Grok（xAI）', 'https://api.x.ai/v1', 'console.x.ai'),

  /// Any other service with the same API as OpenAI.
  other('そのほか（OpenAI 互換）', '', '');

  const CloudProvider(
    this.label,
    this.baseUrl,
    this.console, {
    this.protocol = CloudProtocol.openAi,
    this.defaultModel = '',
  });

  final String label;

  /// Empty if the user has to enter it.
  final String baseUrl;

  /// The site that issues the API keys.
  final String console;
  final CloudProtocol protocol;
  final String defaultModel;
}

/// What the user has set up for one service.
class CloudAccount {
  const CloudAccount({
    required this.provider,
    required this.apiKey,
    required this.model,
    required this.baseUrl,
  });

  final CloudProvider provider;
  final String apiKey;
  final String model;
  final String baseUrl;

  Uri url(String path) =>
      Uri.parse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/$path');
}
