/// Client-side runtime configuration for Maktabatul Kabeer (`com.maktabatulkabeer.app`).
/// Never embeds R2 bucket credentials or server secrets.
class AppConfig {
  const AppConfig({
    required this.environment,
    required this.apiBaseUrl,
    required this.cdnBaseUrl,
    required this.deepLinkHost,
  });

  final String environment;
  final String apiBaseUrl;
  final String cdnBaseUrl;
  final String deepLinkHost;

  static const String packageId = 'com.maktabatulkabeer.app';

  factory AppConfig.fromEnvironment() {
    const env = String.fromEnvironment('APP_ENV', defaultValue: 'development');
    if (env == 'production') {
      return const AppConfig(
        environment: 'production',
        apiBaseUrl: String.fromEnvironment(
          'API_BASE_URL',
          defaultValue: 'https://api.maktabatulkabeer.example.org',
        ),
        cdnBaseUrl: String.fromEnvironment(
          'CDN_BASE_URL',
          defaultValue: 'https://cdn.maktabatulkabeer.example.org',
        ),
        deepLinkHost: 'maktabatulkabeer.example.org',
      );
    }
    return const AppConfig(
      environment: env,
      apiBaseUrl: String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'http://localhost:8080',
      ),
      cdnBaseUrl: String.fromEnvironment(
        'CDN_BASE_URL',
        defaultValue: 'http://localhost:8090',
      ),
      deepLinkHost: 'maktabatulkabeer.example.org',
    );
  }
}
