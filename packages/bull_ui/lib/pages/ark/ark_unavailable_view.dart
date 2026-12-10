import 'package:bull_ui/bull_ui.dart';

final class ArkUnavailableData {
  final String title;
  final String message;

  const ArkUnavailableData({required this.title, required this.message});
}

class ArkUnavailableView extends StatelessWidget {
  final ArkUnavailableData data;
  final VoidCallback? onBack;

  const ArkUnavailableView({
    super.key,
    required this.data,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.md),
          child: Column(
            children: [
              BullTopBar(title: data.title, onBack: onBack),
              Expanded(
                child: Center(
                  child: BullText(
                    data.message,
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
