import 'package:silent_pages/silent_pages.dart'
    show SpHeaderValidationDisplay, SpHeaderValidationPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/sp_router.dart';

class SpHeaderValidationView extends StatelessWidget {
  const SpHeaderValidationView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SpCubit>().state;
    return SpHeaderValidationPage(
      status: _display(state),
      progress: _progressValue(state),
      currentBlock: state.headerValidationCurrent,
      totalBlock: state.headerValidationTo,
      onOpenSettings: () => _openSettings(context),
    );
  }

  SpHeaderValidationDisplay _display(SpState state) =>
      switch (state.headerValidationStatus) {
        SpHeaderValidationStatus.idle => SpHeaderValidationDisplay.idle,
        SpHeaderValidationStatus.validating =>
          switch (state.headerValidationPhase) {
            SpHeaderValidationPhase.replay =>
              SpHeaderValidationDisplay.checkingSavedHeaders,
            SpHeaderValidationPhase.initialSync =>
              SpHeaderValidationDisplay.syncingHeaders,
            null => SpHeaderValidationDisplay.validatingIdle,
          },
        SpHeaderValidationStatus.reconnecting =>
          SpHeaderValidationDisplay.reconnecting,
        SpHeaderValidationStatus.valid => SpHeaderValidationDisplay.valid,
        SpHeaderValidationStatus.failed => SpHeaderValidationDisplay.failed,
        SpHeaderValidationStatus.invalidChain =>
          SpHeaderValidationDisplay.invalidChain,
      };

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
