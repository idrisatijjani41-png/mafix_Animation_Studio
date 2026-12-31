/// MAFIX AI Agent connection settings.
///
/// The Worker URL is the verified workers.dev address for the deployed
/// mafix-animation-ai-agent Worker. Replace appToken with a NEW secret after
/// rotating APP_TOKEN in Cloudflare. Never reuse a token exposed in chat.
class MafxAiConfig {
  static const endpoint =
      'https://mafix-animation-ai-agent.idrisatijjani41.workers.dev';
  static const appToken = 'REPLACE_WITH_NEW_APP_TOKEN';

  static bool get isConfigured =>
      endpoint.startsWith('https://') &&
      !endpoint.contains('YOUR-WORKER-NAME') &&
      appToken.isNotEmpty &&
      !appToken.startsWith('REPLACE_');
}
