import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

/// Typed failures for activating or opening the Post-Apocalypse wallet.
sealed class PostApocalypseFailure extends Failure {
  const PostApocalypseFailure(super.message);
}

final class PostApocalypseNoDefaultWallet extends PostApocalypseFailure {
  const PostApocalypseNoDefaultWallet() : super('No default wallet');
}

final class PostApocalypseUnsupportedNetwork extends PostApocalypseFailure {
  const PostApocalypseUnsupportedNetwork() : super('Unsupported network');
}

final class PostApocalypseSecretFailure extends PostApocalypseFailure {
  final SecretFailure cause;
  PostApocalypseSecretFailure(this.cause) : super(cause.logMessage);
}

final class PostApocalypsePreferencesFailure extends PostApocalypseFailure {
  const PostApocalypsePreferencesFailure() : super('Preferences failed');
}

final class PostApocalypseStorageFailure extends PostApocalypseFailure {
  const PostApocalypseStorageFailure() : super('Storage failed');
}

/// Syncing the Post-Apocalypse wallet failed.
final class PostApocalypseSyncFailure extends PostApocalypseFailure {
  const PostApocalypseSyncFailure() : super('Sync failed');
}
