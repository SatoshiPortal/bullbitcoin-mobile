import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'recoverbull_failure.dart';

/// The server resolved for the active network and the consent stored for it.
///
/// [network] is the identity the port resolved for, so consumers never have to
/// re-derive it: the key-server transport policy is that network's, and a
/// regtest stack alone may publish its server over HTTPS.
typedef RecoverBullEndpointConsent = ({
  Uri server,
  BitcoinNetwork network,
  bool granted,
  int revision,
});

/// The configured runtime's permission, held by the application preferences.
///
/// The server is resolved per call from the active network, so one runtime
/// serves every network and no stored path can pin a server.
abstract interface class RecoverBullPermissionPort {
  @useResult
  Future<Result<RecoverBullEndpointConsent, RecoverBullFailure>>
  readPermission();

  /// Saves consent for [server] only while it is still the server resolved for
  /// the active, authorized network. A later network never reuses it.
  @useResult
  Future<Result<void, RecoverBullFailure>> savePermission(
    Uri server,
    bool granted,
  );
}
