import 'package:receive/receive.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/presentation/receive_failure_l10n.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:receive_pages/receive_pages.dart'
    show ReceivePayjoinSubtitle, ReceivePayjoinTile;
import 'package:flutter_bloc/flutter_bloc.dart';

/// The global Payjoin setting, preserving eligibility and the enable disclaimer.
///
/// A long press opens the Payjoin settings through [onLongPress].
class ReceivePayjoinToggleTile extends StatelessWidget {
  const ReceivePayjoinToggleTile({
    super.key,
    required this.topGap,
    this.onLongPress,
  });
  final double topGap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ReceiveBloc>().state;
    if (state.type != ReceiveType.bitcoin ||
        state.wallet?.signsLocally != true) {
      return const SizedBox.shrink();
    }
    final subtitle = switch (state.advancedOptions.payjoinExplanation) {
      ReceivePayjoinExplanation.awaitingFunds =>
        ReceivePayjoinSubtitle.awaitingFunds,
      ReceivePayjoinExplanation.belowMinimum =>
        ReceivePayjoinSubtitle.belowMinimum,
      ReceivePayjoinExplanation.global => ReceivePayjoinSubtitle.global,
    };
    return BlocListener<ReceiveBloc, ReceiveState>(
      listenWhen: (previous, current) =>
          current.failure is ReceivePayjoinSettingFailure &&
          previous.failure != current.failure,
      listener: (context, next) {
        if (next.failure case final failure?) {
          BullSnackBar.show(context, message: failure.toTranslated(context));
        }
      },
      child: ReceivePayjoinTile(
        topGap: topGap,
        subtitle: subtitle,
        onLongPress: onLongPress,
        enabled: state.payjoinGloballyEnabled ?? false,
        onChanged: !state.isPayjoinToggleable
            ? null
            : (value) {
                context.read<ReceiveBloc>().add(
                  ReceivePayjoinToggled(value, () async {
                    if (!context.mounted) return false;
                    return PayjoinDisclaimerDialog.show(context);
                  }),
                );
              },
      ),
    );
  }
}
