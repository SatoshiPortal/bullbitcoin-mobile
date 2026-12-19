import '../dca/views/dca_review_view.dart' show dcaEveryLabel;
import '../exchange_l10n.dart';

import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart' show FormatAmount;
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullConfirmDialog;
import 'package:bull_ui/pages.dart' show ExchangeDashboardToggleTile;

/// Prototype `ex-dash`: the Recurring buy row, with its amount and
/// frequency while it runs.
class DcaListTile extends StatelessWidget {
  const DcaListTile({
    super.key,
    required this.hasDcaActive,
    required this.dca,
    required this.onActivate,
    required this.onDeactivate,
  });

  final bool hasDcaActive;
  final UserDca? dca;
  final VoidCallback onActivate;
  final Future<void> Function() onDeactivate;

  @override
  Widget build(BuildContext context) {
    return ExchangeDashboardToggleTile(
      label: context.loc.exchangeRecurringBuyTitle,
      icon: Icons.repeat,
      caption: hasDcaActive ? _caption(context) : null,
      value: hasDcaActive,
      onChanged: (value) {
        if (value) {
          onActivate();
        } else {
          _confirmStopDca(context);
        }
      },
    );
  }

  String? _caption(BuildContext context) {
    if (dca case UserDca(:final amount?, :final currency?, :final frequency?)) {
      return context.loc.exchangeDcaHomeCaption(
        FormatAmount.fiat(amount, currency.code, simpleFormat: true),
        dcaEveryLabel(context, frequency),
      );
    }
    return null;
  }

  Future<void> _confirmStopDca(BuildContext context) async {
    final confirmed = await BullConfirmDialog.show(
      context,
      title: context.loc.exchangeDcaCancelDialogTitle,
      message: context.loc.exchangeDcaCancelDialogMessage,
      confirmLabel: context.loc.exchangeDcaCancelDialogConfirmButton,
      cancelLabel: context.loc.exchangeDcaCancelDialogCancelButton,
      destructive: true,
    );
    if (confirmed && context.mounted) {
      await onDeactivate();
    }
  }
}
