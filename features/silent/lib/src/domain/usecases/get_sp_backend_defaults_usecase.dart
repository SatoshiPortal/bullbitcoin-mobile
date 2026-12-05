import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_backend_defaults.dart';
import 'package:silent/src/domain/ports/sp_backend_probe_port.dart';
import 'package:silent/src/domain/regtest_silent_payments_profile.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/sp_config.dart';

typedef RegtestSilentPaymentsResolver =
    RegtestSilentPaymentsProfile? Function();

/// Resolves the default backend URLs for a network.
///
/// The other networks use the static [SpConfig] endpoints and resolve
/// immediately. Regtest resolves from the local stack this build selects, and
/// only falls back to the probe over FFI (off the UI isolate) when that stack
/// publishes no Blindbit server, as the hosted one does. Keeps the FFI call out
/// of the presentation layer.
class GetSpBackendDefaultsUsecase {
  final SpBackendProbePort _probe;
  final RegtestSilentPaymentsResolver _regtestProfile;

  GetSpBackendDefaultsUsecase({
    required this._probe,
    RegtestSilentPaymentsResolver resolveRegtestProfile =
        RegtestSilentPaymentsProfile.fromBuildEnvironment,
  }) : _regtestProfile = resolveRegtestProfile;

  @useResult
  Future<Result<SpBackendDefaults, SilentFailure>> execute(
    BitcoinNetwork network,
  ) {
    final defaults = SpConfig.staticDefaults(network);
    if (defaults != null) return Future.value(Ok(defaults));

    // A local stack fixes both regtest backends, so only a build without one
    // has to discover them at runtime.
    final profile = _regtestProfile();
    if (profile == null) return _probe.fetchRegtestDefaults();
    return Future.value(
      Ok(
        SpBackendDefaults(
          blindbitUrl: profile.blindbitUrl,
          electrumUrl: profile.electrumUrl,
        ),
      ),
    );
  }
}
