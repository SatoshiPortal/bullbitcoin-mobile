import 'package:bull_ui/bull_ui.dart';

import 'ark_l10n.dart' show arkLocalizationsOf;

class ArkUnavailablePage extends StatelessWidget {
  final VoidCallback? onBack;

  const ArkUnavailablePage({super.key, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    return BullScaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.md),
          child: Column(
            children: [
              BullTopBar(title: loc.arkTitle, onBack: onBack),
              Expanded(
                child: Center(
                  child: BullText(
                    loc.arkNativeUnavailable,
                    role: BullTextRole.body,
                    color: context.bull.error,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
