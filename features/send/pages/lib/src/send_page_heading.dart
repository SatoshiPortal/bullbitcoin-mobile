import 'package:bull_ui/bull_ui.dart';

/// The display heading and supporting copy at the start of a Send tools page.
final class SendPageHeading extends StatelessWidget {
  final String title;
  final String description;

  const SendPageHeading({
    super.key,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          style: context.bullType.pageTitle.copyWith(color: context.bull.text),
        ),
      ),
      const Gap(BullSpacing.xs),
      BullText(
        description,
        style: context.bullType.body,
        color: context.bull.textMuted,
      ),
    ],
  );
}
