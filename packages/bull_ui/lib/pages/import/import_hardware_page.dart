import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullInfoCard,
        BullText,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';

typedef ImportHardwareActionData = ({String label, VoidCallback onPressed});

class ImportHardwarePage extends StatelessWidget {
  final String title;
  final String description;
  final ImageProvider<Object> illustration;
  final Size layoutSize;
  final String? warning;
  final List<ImportHardwareActionData> actions;

  const ImportHardwarePage({
    super.key,
    required this.title,
    required this.description,
    required this.illustration,
    required this.layoutSize,
    required this.actions,
    this.warning,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: Padding(
      padding: EdgeInsets.symmetric(horizontal: layoutSize.width * 0.05),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          BullText(
            description,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
            textAlign: .center,
            maxLines: 2,
          ),
          if (warning case final warning?) ...[
            Gap(layoutSize.height * 0.03),
            BullInfoCard(
              description: warning,
              tagColor: context.bull.warning,
              bgColor: context.bull.warningContainer,
            ),
          ],
          Gap(layoutSize.height * 0.05),
          Image(image: illustration, height: 200, width: 200),
          Gap(layoutSize.height * 0.05),
          Column(
            children: [
              for (final (index, action) in actions.indexed) ...[
                if (index != 0) Gap(layoutSize.height * 0.02),
                BullButton.secondary(
                  size: BullButtonSize.small,
                  label: action.label,
                  onPressed: action.onPressed,
                ),
              ],
            ],
          ),
        ],
      ),
    ),
  );
}
