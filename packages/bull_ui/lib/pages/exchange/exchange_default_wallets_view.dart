import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeDefaultWalletsView extends StatelessWidget {
  final String title;
  final Widget editor;
  final VoidCallback onBack;

  const ExchangeDefaultWalletsView({
    required this.title,
    required this.editor,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bull.background,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: title, onBack: onBack),
      ),
      body: editor,
    );
  }
}

class ExchangeDefaultWalletsEditorView extends StatelessWidget {
  final Widget bitcoin;
  final Widget lightning;
  final Widget liquid;
  final String? description;
  final EdgeInsetsGeometry padding;
  final Widget? footer;

  const ExchangeDefaultWalletsEditorView({
    required this.bitcoin,
    required this.lightning,
    required this.liquid,
    this.description,
    this.padding = const EdgeInsets.all(16),
    this.footer,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (description case final description?) ...[
                BullText(
                  description,
                  style: context.bullType.body.copyWith(
                    color: context.bull.outline,
                  ),
                ),
                const SizedBox(height: 24),
              ],
              bitcoin,
              const SizedBox(height: 24),
              lightning,
              const SizedBox(height: 24),
              liquid,
              if (footer case final footer?) ...[
                const SizedBox(height: 24),
                footer,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
