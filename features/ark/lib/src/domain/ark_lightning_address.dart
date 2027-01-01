import 'package:ark/ark.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'ark_failure.dart';

/// The part of a Lightning address before the `@`. The rule is the server's.
abstract final class ArkLightningHandle {
  static const maximumLength = 64;
  static final _rule = RegExp(r'^[a-z0-9._-]{1,64}$');

  static bool isValid(String handle) => _rule.hasMatch(handle);
}

/// Why the server refused a handle.
enum ArkLightningAddressRefusal {
  taken,
  reserved,

  /// The phone's clock is too far from the server's.
  clock,

  /// Anything else: the server's own words say why.
  other,
}

sealed class ArkLightningAddressOutcome {
  const ArkLightningAddressOutcome();
}

final class ArkLightningAddressRegistered extends ArkLightningAddressOutcome {
  final String address;
  const ArkLightningAddressRegistered(this.address);
}

final class ArkLightningAddressRefused extends ArkLightningAddressOutcome {
  final ArkLightningAddressRefusal reason;

  /// The server's words.
  final String message;
  const ArkLightningAddressRefused(this.reason, this.message);
}

/// The Lightning address that pays an Ark account. An account has one, for good: nothing here changes or removes it, because a freed address is anyone's to take.
abstract interface class ArkLightningAddressPort {
  /// What follows the `@`.
  String get domain;

  /// The address saved on this phone. Asks no server.
  @useResult
  Future<Result<String?, ArkFailure>> saved(ArkAccountId account);

  /// The saved address or, when this phone has none, the one the server holds for the account, which is how a restored wallet finds its address again. Null when the account has none.
  @useResult
  Future<Result<String?, ArkFailure>> read(ArkAccountId account);

  @useResult
  Future<Result<ArkLightningAddressOutcome, ArkFailure>> register(
    ArkAccountId account,
    String handle,
  );
}
