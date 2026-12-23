/// Only public client configuration belongs here. Never add a database password,
/// access token, service_role key, or sb_secret key to an Android build.
class CloudConfig {
  final String url, publishableKey;
  const CloudConfig(this.url, this.publishableKey);

  static const build = CloudConfig(
    String.fromEnvironment('SUPABASE_URL'),
    String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  bool get configured {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.endsWith('.supabase.co') &&
        uri.userInfo.isEmpty &&
        uri.path.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        publishableKey.startsWith('sb_publishable_');
  }
}
