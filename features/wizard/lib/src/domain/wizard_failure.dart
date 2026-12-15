import 'package:primitives/primitives.dart';

sealed class WizardFailure extends Failure {
  const WizardFailure(super.logMessage);
}

final class WizardStorageFailure extends WizardFailure {
  const WizardStorageFailure() : super('Wizard storage unavailable');
}

enum WizardServerProbeFailureKind {
  unreachable,
  tls,
  wrongNetwork,
  invalidProtocol,
  timeout,
}

final class WizardServerProbeFailure extends WizardFailure {
  final WizardServerProbeFailureKind kind;

  const WizardServerProbeFailure(this.kind) : super(null);
}
