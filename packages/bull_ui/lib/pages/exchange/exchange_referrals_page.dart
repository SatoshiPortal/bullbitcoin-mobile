import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeReferralsPage extends StatelessWidget {
  final String title;
  final String joinMissionTitle;
  final String contactSupportMessage;
  final String applyToJoinMessage;
  final String missionLink;
  final VoidCallback onBack;
  final VoidCallback onMission;

  const ExchangeReferralsPage({
    required this.title,
    required this.joinMissionTitle,
    required this.contactSupportMessage,
    required this.applyToJoinMessage,
    required this.missionLink,
    required this.onBack,
    required this.onMission,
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
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: context.bull.surface,
                  borderRadius: BorderRadius.circular(context.bullShapes.card),
                  boxShadow: [
                    BoxShadow(
                      color: context.bull.overlay.withValues(alpha: 0.05),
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
                    Semantics(
                      header: true,
                      child: Text(
                        joinMissionTitle,
                        style: context.bullType.body
                            .copyWith(fontWeight: FontWeight.w500)
                            .copyWith(color: context.bull.onSurface),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      contactSupportMessage,
                      style: context.bullType.body.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      applyToJoinMessage,
                      style: context.bullType.body.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      link: true,
                      child: InkWell(
                        onTap: onMission,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.topStart,
                            widthFactor: 1,
                            heightFactor: 1,
                            child: Text(
                              missionLink,
                              style: context.bullType.body
                                  .copyWith(fontWeight: FontWeight.w500)
                                  .copyWith(
                                    color: context.bull.primary,
                                    decoration: TextDecoration.underline,
                                  ),
                            ),
                          ),
                        ),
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
