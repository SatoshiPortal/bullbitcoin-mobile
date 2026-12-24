import 'dart:async';

import 'package:bull_exchange/src/autobuy/presentation/autobuy_bloc.dart';
import 'package:bull_exchange/src/autobuy/presentation/autobuy_switch.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullButtonSize, BullConfirmDialog, BullShimmerLine;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeDashboardToggleTile;
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// The home card's AutoBuy switch, built from [AutoBuySwitchState]: on opens
/// the activation flow, off asks and deactivates.
class AutoBuyHomeCard extends StatelessWidget {
  const AutoBuyHomeCard({super.key, required this.onActivate});

  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AutoBuySwitchBloc>().state;
    final problem = switch (state) {
      SwitchShown(problem: SwitchWriteRefused(:final refusal)) =>
        refusal.toTranslated(context),
      SwitchShown(problem: SwitchWriteFailed()) =>
        context.loc.autoBuyUpdateError,
      SwitchDeactivating(confirm: ConfirmUnverified()) =>
        context.loc.exchangeStepUnverified,
      SwitchShown() || SwitchDeactivating() || SwitchSessionEnded() => null,
    };
    // Prototype `ex-dash`: the Auto-buy row and what it does.
    final label = context.loc.autoBuyTitle;
    final caption = context.loc.autoBuyHomeCaption;
    const icon = Icons.bolt;
    return switch (state) {
      SwitchDeactivating(confirm: ConfirmUnverified()) =>
        ExchangeDashboardToggleTile.withControl(
          label: label,
          icon: icon,
          caption: caption,
          control: BullButton.secondary(
            label: context.loc.exchangeStepCheckAgain,
            size: BullButtonSize.small,
            compact: true,
            onPressed: () => context.read<AutoBuySwitchBloc>().add(
              const SwitchRetryPressed(),
            ),
          ),
          problem: problem,
        ),
      SwitchDeactivating() => ExchangeDashboardToggleTile.withControl(
        label: label,
        icon: icon,
        caption: caption,
        control: const BullShimmerLine(
          width: 48,
          height: 24,
          padding: EdgeInsets.zero,
        ),
        problem: problem,
      ),
      SwitchShown(:final active, :final restricted) =>
        ExchangeDashboardToggleTile(
          label: label,
          icon: icon,
          caption: caption,
          value: active,
          onChanged: restricted
              ? null
              : (value) => value
                    ? onActivate()
                    : unawaited(_confirmDeactivate(context)),
          problem: problem,
        ),
      SwitchSessionEnded(:final active) => ExchangeDashboardToggleTile(
        label: label,
        icon: icon,
        caption: caption,
        value: active,
        onChanged: null,
      ),
    };
  }

  /// Prototype `ex-autobuy-off`: Keep it or Turn off.
  Future<void> _confirmDeactivate(BuildContext context) async {
    final bloc = context.read<AutoBuySwitchBloc>();
    final confirmed = await BullConfirmDialog.show(
      context,
      title: context.loc.autoBuyCancelTitle,
      message: context.loc.autoBuyCancelMessage,
      confirmLabel: context.loc.autoBuyDeactivateConfirm,
      cancelLabel: context.loc.autoBuyKeepIt,
    );
    if (confirmed) bloc.add(const SwitchDeactivatePressed());
  }
}
