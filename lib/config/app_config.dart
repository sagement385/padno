/// Central brand, release-mode, and legal contact configuration for Padno.
class PadnoConfig {
  PadnoConfig._();

  static const String appName = 'Padno';
  static const String appTagline = '태블릿 필기 노트';
  static const String bundleId = 'com.padno.app';
  static const String supportEmail = 'geonugjo506@naver.com';

  /// Free 1st App Store launch flag.
  /// Set to `true` after Korean business registration and App Store Connect IAP setup.
  static const bool enablePaidSubscriptions = false;

  /// Public legal/support URLs (update username once GitHub Pages is published).
  static const String supportUrl = 'https://sagement385.github.io/padno/support.html';
  static const String privacyPolicyUrl = 'https://sagement385.github.io/padno/privacy.html';
  static const String termsOfServiceUrl = 'https://sagement385.github.io/padno/terms.html';
}
