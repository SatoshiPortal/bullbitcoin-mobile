import 'package:bull_ui/bull_ui.dart';

/// A big headline, a few muted lines and the footer actions that follow
/// from them: the layout of exchange pages that only point elsewhere.
final class ExchangeExplainerPage extends StatelessWidget {
  final String title;
  final String headline;
  final List<String> lines;
  final BullStackAction action;
  final List<BullStackAction> secondary;
  final VoidCallback onBack;

  const ExchangeExplainerPage({
    required this.title,
    required this.headline,
    required this.action,
    required this.onBack,
    this.lines = const [],
    this.secondary = const [],
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    return BullPageShell(
      title: title,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            child: Text(
              headline,
              style: type.pageTitle.copyWith(color: colors.text),
            ),
          ),
          for (final line in lines) ...[
            const Gap(BullSpacing.sm),
            Text(line, style: type.body.copyWith(color: colors.textMuted)),
          ],
        ],
      ),
      footer: BullActionStack(primary: action, secondary: secondary),
    );
  }
}
