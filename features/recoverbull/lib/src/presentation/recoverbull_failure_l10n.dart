import 'package:bull_ui/bull_ui.dart' show BuildContext;

import '../domain/recoverbull_failure.dart';
import '../l10n/context_localizations.dart';

extension RecoverBullFailureL10n on RecoverBullFailure {
  String toTranslated(BuildContext context) => switch (this) {
    RecoverBullStorageFullFailure() => context.loc.recoverbullStorageFull,
    RecoverBullStorageDamagedFailure() => context.loc.recoverbullStorageDamaged,
    RecoverBullJournalFailure() => context.loc.recoverbullJournalUnavailable,
    VaultPassphraseRequiredFailure() =>
      context.loc.recoverbullPassphraseRequired,
    VaultPassphraseAcknowledgementFailure() =>
      context.loc.recoverbullPassphraseAcknowledgement,
    VaultInvalidFailure() => context.loc.recoverbullErrorInvalidVaultFile,
    VaultDecryptionFailure() => context.loc.recoverbullErrorDecryptFailed,
    VaultWalletMismatchFailure() =>
      context.loc.recoverbullErrorVaultBelongsToAnotherWallet,
    KeyServerFailure(kind: KeyServerFailureKind.credentials) =>
      context.loc.recoverbullErrorInvalidCredentials,
    KeyServerFailure(kind: KeyServerFailureKind.login) =>
      context.loc.recoverbullErrorServerLogin,
    KeyServerFailure(
      kind: KeyServerFailureKind.locked,
      retryAfter: final Duration delay,
    ) =>
      context.loc.recoverbullLockoutWithDuration(
        _lockoutDuration(context, delay),
      ),
    KeyServerFailure(kind: KeyServerFailureKind.locked) =>
      context.loc.recoverbullLockoutAlert,
    KeyServerFailure(:final cause?) => switch (cause) {
      KeyServerUnreachableCause.circuitTimeout =>
        context.loc.recoverbullServerCircuitTimeout,
      KeyServerUnreachableCause.torNetworkUnreachable =>
        context.loc.recoverbullServerTorNetworkUnreachable,
      KeyServerUnreachableCause.onionUnreachable =>
        context.loc.recoverbullServerOnionUnreachable,
      KeyServerUnreachableCause.connectionRefused =>
        context.loc.recoverbullServerConnectionRefused,
      KeyServerUnreachableCause.proxyGone =>
        context.loc.recoverbullServerTorSessionGone,
      KeyServerUnreachableCause.httpError =>
        context.loc.recoverbullServerHttpError,
      KeyServerUnreachableCause.badResponse =>
        context.loc.recoverbullServerBadResponse,
    },
    KeyServerFailure() => context.loc.recoverbullErrorConnectionFailed,
    ExternalTorProxyUnavailableFailure() =>
      context.loc.torSettingsExternalProxyUnavailableDescription,
    VaultSecretMissingFailure() ||
    VaultKeystoreLockedFailure() ||
    VaultStorageFailure() ||
    VaultUnsupportedSecretFailure() ||
    VaultContextChangedFailure() ||
    VaultWalletMissingFailure() ||
    VaultCancelledFailure() ||
    RecoverBullUnexpectedFailure() => context.loc.recoverbullGenericFailure,
  };

  String _lockoutDuration(BuildContext context, Duration delay) {
    final loc = context.loc;
    if (delay.inDays >= 1) return loc.recoverbullLockoutDays(delay.inDays);
    if (delay.inHours >= 1) return loc.recoverbullLockoutHours(delay.inHours);
    if (delay.inMinutes >= 1) {
      return loc.recoverbullLockoutMinutes(delay.inMinutes);
    }
    return loc.recoverbullLockoutSeconds(
      delay.inSeconds < 1 ? 1 : delay.inSeconds,
    );
  }
}

/// A fixed, untranslated label naming the exact transport reason, shown under the message so a report names it.
extension KeyServerFailureDetail on KeyServerFailure {
  String? get technicalLabel => switch (cause) {
    KeyServerUnreachableCause.circuitTimeout => 'Tor: connect timeout',
    KeyServerUnreachableCause.torNetworkUnreachable =>
      'Tor: network unreachable',
    KeyServerUnreachableCause.onionUnreachable => 'Tor: onion unreachable',
    KeyServerUnreachableCause.connectionRefused => 'Tor: connection refused',
    KeyServerUnreachableCause.proxyGone => 'Tor: session closed',
    KeyServerUnreachableCause.httpError => 'HTTP ${httpStatus ?? '?'}',
    KeyServerUnreachableCause.badResponse => 'Server: bad response',
    null => null,
  };
}
