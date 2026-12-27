import 'package:bull_ui/bull_ui.dart' show BullThemeX, BullTypographyX;
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';

/// Why the action the user just took under a payment status failed.
class StatusActionFailure extends StatelessWidget {
  final TransactionFailure failure;

  const StatusActionFailure(this.failure, {super.key});

  @override
  Widget build(BuildContext context) => Text(
    failure.toTranslated(context),
    style: context.bullType.body.copyWith(color: context.bull.error),
  );
}
