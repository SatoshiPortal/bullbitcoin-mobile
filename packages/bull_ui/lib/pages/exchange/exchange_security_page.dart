import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

final class ExchangeSecurityPage extends StatelessWidget {
  final String title;
  final String description;
  final String accessSettingsLabel;
  final VoidCallback onBack;
  final VoidCallback? onAccessSettings;

  const ExchangeSecurityPage({
    required this.title,
    required this.description,
    required this.accessSettingsLabel,
    required this.onBack,
    required this.onAccessSettings,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: title, onBack: onBack),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(context.bullShapes.card),
                  boxShadow: [
                    BoxShadow(
                      color: colors.overlay.withValues(alpha: 0.05),
                      spreadRadius: 1,
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: .start,
                  mainAxisSize: .min,
                  children: [
                    BullText(
                      description,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: BullButton.secondary(
                        label: accessSettingsLabel,
                        onPressed: onAccessSettings,
                        iconData: Icons.arrow_forward,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
