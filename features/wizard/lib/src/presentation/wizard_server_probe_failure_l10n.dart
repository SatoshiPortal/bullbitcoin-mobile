import 'package:flutter/widgets.dart' show BuildContext;
import 'package:wizard/src/domain/wizard_failure.dart';
import 'package:wizard/src/wizard_localizations_context.dart';

extension WizardServerProbeFailureL10n on WizardServerProbeFailure {
  String toTranslated(BuildContext context, {required bool electrum}) {
    final loc = context.loc;
    return switch (kind) {
      .unreachable => loc.wizardServerUnreachable,
      .tls => loc.wizardServerTlsFailed,
      .wrongNetwork => loc.wizardServerWrongNetwork,
      .invalidProtocol =>
        electrum ? loc.wizardServerNotElectrum : loc.wizardServerNotMempool,
      .timeout => loc.wizardServerTimedOut,
    };
  }
}
