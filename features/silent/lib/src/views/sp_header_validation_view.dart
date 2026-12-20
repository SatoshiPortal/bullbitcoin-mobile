import 'package:bull_ui/pages.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_header_validation_l10n.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/sp_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class SpHeaderValidationView extends StatelessWidget {
  const SpHeaderValidationView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SpCubit>().state;
    final invalidChain =
        state.headerValidationStatus == SpHeaderValidationStatus.invalidChain;
    // Servers only help once validation has failed; while it runs or is valid
    // there is nothing to change there.
    final offerServers =
        invalidChain ||
        state.headerValidationStatus == SpHeaderValidationStatus.failed;
    final progress = _progressValue(state);
    final percent = (progress * 100).round();

    return SpHeaderValidationPage(
      title: context.silentLoc.silentHeaderValidationTitle,
      status: state.headerValidationLabel(context),
      tone: state.headerValidationTone,
      description:
          state.headerValidationStatus == SpHeaderValidationStatus.validating
          ? context.silentLoc.silentHeaderValidationDescription
          : null,
      // A wrong chain is fixed by another server, so the warning and the
      // button both lead to the servers.
      warning: invalidChain
          ? (
              title: context.silentLoc.silentHeaderValidationInvalidChain,
              body: context.silentLoc.silentHeaderValidationInvalidChainDetail,
            )
          : null,
      actionLabel: offerServers
          ? context.silentLoc.silentSettingsBackendConfig
          : null,
      onAction: offerServers ? () => _openSettings(context) : null,
      // The chain was wiped, so there is no progress to show.
      progress: invalidChain ? null : progress,
      progressLabel: _progressLabel(context, state),
      percentLabel: context.silentLoc.silentScanPercent('$percent'),
    );
  }

  /// Returns to settings when this screen was opened from there, so the two
  /// never stack on each other; otherwise opens them.
  void _openSettings(BuildContext context) {
    final matches = GoRouter.of(context)
        .routerDelegate
        .currentConfiguration
        .matches;
    final below = matches.length < 2 ? null : matches[matches.length - 2].route;
    if (below is GoRoute && below.name == SpRoute.spSettings.name) {
      context.pop();
    } else {
      context.pushNamed(SpRoute.spSettings.name);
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
