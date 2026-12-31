/// MAFIX AI Agent connection settings.
///
/// The Worker URL is the verified workers.dev address for the deployed
/// mafix-animation-ai-agent Worker. Replace appToken with a NEW secret after
/// rotating APP_TOKEN in Cloudflare. Never reuse a token exposed in chat.
class MafxAiConfig {
  static const endpoint =
      'https://mafix-animation-ai-agent.idrisatijjani41.workers.dev';
  static const appToken = '52285878e2f72e53f1f0392679c77e0854741c2dbf1e550c307807080ec221d3';

  static bool get isConfigured =>
      endpoint.startsWith('https://') &&
      !endpoint.contains('YOUR-WORKER-NAME') &&
      appToken.isNotEmpty &&
      !appToken.startsWith('REPLACE_');
}
