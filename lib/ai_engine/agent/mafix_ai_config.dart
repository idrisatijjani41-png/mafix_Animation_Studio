/// MAFIX AI Agent connection settings.
///
/// The private Worker token is deliberately NOT stored in this file.
/// It is entered once by the user and stored in Android secure storage.
class MafxAiConfig {
  static const endpoint =
      'https://mafix-animation-ai-agent.idrisatijjani41.workers.dev';

  static bool get isConfigured =>
      endpoint.startsWith('https://') &&
      !endpoint.contains('YOUR-WORKER-NAME');
}
