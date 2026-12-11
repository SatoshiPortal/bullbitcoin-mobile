import 'package:bull_ui/bull_ui.dart';

/// What is being confirmed: the arrow in its circle, the title, the amount.
class ArkReviewHeader extends StatelessWidget {
  final String title;
  final String amount;

  /// The app's confirmation arrow; bull_ui's arrow without it.
  final Widget? icon;

  const ArkReviewHeader({
    super.key,
    required this.title,
    required this.amount,
    this.icon,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: BullConfirmationHeader(
      title: title,
      amount: amount,
      icon:
          icon ??
          BullIcon(
            BullIcons.arrowUpward,
            size: 24,
            color: context.bull.secondary,
          ),
    ),
  );
}

/// The confirmation's rows, each followed by a thin line, as in the app.
class ArkReviewFacts extends StatelessWidget {
  final List<Widget> children;

  const ArkReviewFacts({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, child) in children.indexed) ...[
        if (index > 0)
          Container(height: 1, color: context.bull.secondaryFixedDim),
        child,
      ],
      Container(height: 1, color: context.bull.secondaryFixedDim),
    ],
  );
}

/// One row: a muted label left, the value right, in the app's styles.
class ArkReviewFact extends StatelessWidget {
  final String label;
  final String value;

  /// A smaller line under the value, such as its fiat equivalent.
  final String? detail;

  const ArkReviewFact({
    super.key,
    required this.label,
    required this.value,
    this.detail,
  });

  @override
  Widget build(BuildContext context) => BullConfirmationRow(
    title: label,
    details: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        BullText(
          value,
          style: context.bullType.body
              .copyWith(fontWeight: FontWeight.w500)
              .copyWith(color: context.bull.secondary),
          textAlign: TextAlign.end,
        ),
        if (detail case final text?)
          BullText(
            text,
            style: context.bullType.caption.copyWith(
              color: context.bull.secondary,
            ),
            textAlign: TextAlign.end,
          ),
      ],
    ),
  );
}
