/// A server address the user typed before the app owned a database.
///
/// The wizard validates the address and checks clearnet connections before
/// staging. The owning capabilities validate again when applying the choice
/// after initialization, when onion services can also be reached.
final class WizardServerChoice {
  final String url;

  /// Whether the probe must use TLS, already resolved from the address form
  /// (`:s` / `:t` suffix, `.onion` host or the scheme).
  final bool enableSsl;

  const WizardServerChoice._(this.url, this.enableSsl);

  bool get isOnion =>
      (Uri.tryParse(url.contains('://') ? url : 'http://$url')?.host
          .toLowerCase()
          .endsWith('.onion') ??
      false);

  /// Trims [url] and keeps [enableSsl]; null when nothing usable was typed.
  static WizardServerChoice? tryCreate(String url, {required bool enableSsl}) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    return WizardServerChoice._(trimmed, enableSsl);
  }
}
