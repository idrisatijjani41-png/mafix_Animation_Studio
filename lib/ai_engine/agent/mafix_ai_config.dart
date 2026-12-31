/// MAFIX AI connection settings.
///
/// After deploying the Cloudflare Worker, replace both placeholders.
/// Keep this app private: the app token is embedded in the APK and can be
/// extracted. It is a basic personal-app gate, not strong user authentication.
class MafxAiConfig {
  static const endpoint = 'https://YOUR-WORKER-NAME.YOUR-SUBDOMAIN.workers.dev';
  static const appToken = 'REPLACE_WITH_THE_SAME_RANDOM_TOKEN_AS_WORKER_SECRET';
  static bool get isConfigured =>
      endpoint.startsWith('https://') &&
      !endpoint.contains('YOUR-WORKER-NAME') &&
      appToken.isNotEmpty &&
      !appToken.startsWith('REPLACE_');
}
