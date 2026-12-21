import 'package:bull_ui/bull_ui.dart';

class PinSettingProgressPage extends StatelessWidget {
  final String title;
  final String description;

  const PinSettingProgressPage({
    super.key,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      body: BullStackedPage(
        bottomChild: const SizedBox.shrink(),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(40, 0, 40, 30),
            child: Column(
              children: [
                const SizedBox(
                  width: 160,
                  child: BullFadingLinearProgress(trigger: true),
                ),
                const Gap(BullSpacing.md),
                Semantics(
                  header: true,
                  child: BullText(
                    title,
                    role: BullTextRole.subtitle,
                    fontWeight: FontWeight.bold,
                    textAlign: TextAlign.center,
                  ),
                ),
                const Gap(BullSpacing.md),
                BullText(
                  description,
                  role: BullTextRole.label,
                  fontWeight: FontWeight.w400,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
