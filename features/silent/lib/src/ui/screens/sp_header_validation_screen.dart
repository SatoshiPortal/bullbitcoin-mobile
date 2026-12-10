import 'package:bull_ui/pages.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SpHeaderValidationScreen extends StatelessWidget {
  const SpHeaderValidationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SpCubit>().state;
    final invalidChain =
        state.headerValidationStatus == SpHeaderValidationStatus.invalidChain;
    final failed =
        invalidChain ||
        state.headerValidationStatus == SpHeaderValidationStatus.failed;
    final progress = _progressValue(state);
    final percent = (progress * 100).round();

    return SpHeaderValidationView(
      title: context.silentLoc.silentHeaderValidationTitle,
      status: _title(context, state),
      description:
          state.headerValidationStatus == SpHeaderValidationStatus.validating
          ? context.silentLoc.silentHeaderValidationDescription
          : null,
      invalidChainDetail: invalidChain
          ? context.silentLoc.silentHeaderValidationInvalidChainDetail
          : null,
      failed: failed,
      // The chain was wiped, so there is no progress to show.
      progress: invalidChain ? null : progress,
      progressLabel: _progressLabel(context, state),
      percentLabel: context.silentLoc.silentScanPercent('$percent'),
    );
  }

  String _title(BuildContext context, SpState state) {
    switch (state.headerValidationStatus) {
      case SpHeaderValidationStatus.idle:
        return context.silentLoc.silentHeaderValidationIdle;
      case SpHeaderValidationStatus.validating:
        return switch (state.headerValidationPhase) {
          SpHeaderValidationPhase.replay =>
            context.silentLoc.silentHeaderValidationReplay,
          SpHeaderValidationPhase.initialSync =>
            context.silentLoc.silentHeaderValidationInitialSync,
          null => context.silentLoc.silentHeaderValidationIdle,
        };
      case SpHeaderValidationStatus.reconnecting:
        return context.silentLoc.silentHeaderValidationReconnecting;
      case SpHeaderValidationStatus.valid:
        return context.silentLoc.silentHeaderValidationValid;
      case SpHeaderValidationStatus.failed:
        return context.silentLoc.silentHeaderValidationFailed;
      case SpHeaderValidationStatus.invalidChain:
        return context.silentLoc.silentHeaderValidationInvalidChain;
    }
  }

  String _progressLabel(BuildContext context, SpState state) {
    final current = state.headerValidationCurrent;
    final total = state.headerValidationTo;
    if (current == null || total == null) return '';
    return context.silentLoc.silentScanBlockProgress('$current', '$total');
  }

  double _progressValue(SpState state) =>
      switch (state.headerValidationStatus) {
        SpHeaderValidationStatus.valid => 1.0,
        SpHeaderValidationStatus.validating => state.headerValidationProgress,
        SpHeaderValidationStatus.reconnecting => state.headerValidationProgress,
        SpHeaderValidationStatus.failed => state.headerValidationProgress,
        SpHeaderValidationStatus.invalidChain => 0.0,
        SpHeaderValidationStatus.idle => 0.0,
      };
}
