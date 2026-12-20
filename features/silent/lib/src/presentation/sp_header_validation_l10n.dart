import 'package:bull_ui/bull_ui.dart' show BullStatusTone;
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_state.dart';

/// How header validation reads wherever it is shown: its status line and the
/// tone of the dot beside it.
extension SpHeaderValidationL10n on SpState {
  String headerValidationLabel(BuildContext context) {
    final loc = context.silentLoc;
    return switch (headerValidationStatus) {
      SpHeaderValidationStatus.idle => loc.silentHeaderValidationIdle,
      SpHeaderValidationStatus.validating => switch (headerValidationPhase) {
        SpHeaderValidationPhase.replay => loc.silentHeaderValidationReplay,
        SpHeaderValidationPhase.initialSync =>
          loc.silentHeaderValidationInitialSync,
        null => loc.silentHeaderValidationIdle,
      },
      SpHeaderValidationStatus.reconnecting =>
        loc.silentHeaderValidationReconnecting,
      SpHeaderValidationStatus.valid => loc.silentHeaderValidationValid,
      SpHeaderValidationStatus.failed => loc.silentHeaderValidationFailed,
      SpHeaderValidationStatus.invalidChain =>
        loc.silentHeaderValidationInvalidChain,
    };
  }

  BullStatusTone get headerValidationTone => switch (headerValidationStatus) {
    SpHeaderValidationStatus.valid => BullStatusTone.success,
    SpHeaderValidationStatus.validating ||
    SpHeaderValidationStatus.reconnecting => BullStatusTone.warning,
    SpHeaderValidationStatus.failed ||
    SpHeaderValidationStatus.invalidChain => BullStatusTone.error,
    SpHeaderValidationStatus.idle => BullStatusTone.neutral,
  };
}
