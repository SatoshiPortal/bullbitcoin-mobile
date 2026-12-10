import 'package:bull_ui/bull_ui.dart';

class PinSettingProgressView extends StatelessWidget {
  final String title;
  final String description;

  const PinSettingProgressView({
    super.key,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.surface,
      body: BullStackedPage(
        bottomChild: const SizedBox.shrink(),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(40, 0, 40, 30),
            child: Column(
              children: [
                const BullLoader.large(),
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
