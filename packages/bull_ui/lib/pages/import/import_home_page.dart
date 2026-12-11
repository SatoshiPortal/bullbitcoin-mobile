import 'package:bull_ui/bull_ui.dart'
    show BullTabMenuVerticalButton, BullText, BullTypographyX, Gap;
import 'package:material_ui/material_ui.dart';

typedef ImportHomeActionData = ({String title, VoidCallback onTap});

class ImportHomePage extends StatelessWidget {
  final String title;
  final String genericTitle;
  final List<ImportHomeActionData> genericActions;
  final String hardwareTitle;
  final List<ImportHomeActionData> hardwareActions;

  const ImportHomePage({
    super.key,
    required this.title,
    required this.genericTitle,
    required this.genericActions,
    required this.hardwareTitle,
    required this.hardwareActions,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            const Gap(16),
            ..._section(context, genericTitle, genericActions),
            if (hardwareActions.isNotEmpty)
              Column(
                crossAxisAlignment: .stretch,
                children: [
                  const Gap(24),
                  ..._section(context, hardwareTitle, hardwareActions),
                ],
              ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _section(
    BuildContext context,
    String title,
    List<ImportHomeActionData> actions,
  ) => [
    Semantics(
      header: true,
      child: BullText(
        title,
        style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      ),
    ),
    const Gap(12),
    for (final (index, action) in actions.indexed) ...[
      if (index != 0) const Gap(16),
      BullTabMenuVerticalButton(title: action.title, onTap: action.onTap),
    ],
  ];
}
