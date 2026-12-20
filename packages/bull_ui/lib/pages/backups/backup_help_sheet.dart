import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Copy of [BackupHelpSheet].
final class BackupHelpCopy {
  const BackupHelpCopy({
    required this.title,
    required this.closeLabel,
    required this.losePhysical,
    required this.encryptedVault,
    required this.physicalRecommendation,
    required this.physicalRecommendationText,
    required this.encryptedRecommendation,
    required this.encryptedRecommendationText,
    required this.moreInfo,
  });

  final String title;
  final String closeLabel;
  final String losePhysical;
  final String encryptedVault;
  final String physicalRecommendation;
  final String physicalRecommendationText;
  final String encryptedRecommendation;
  final String encryptedRecommendationText;
  final String moreInfo;
}

/// The sheet that explains how to choose between the two backup options.
///
/// Presented by [BackupOptionsPage] through its `help` slot, so the screen and
/// its explanation render together in the app and in the dev atlas.
class BackupHelpSheet extends StatelessWidget {
  const BackupHelpSheet({super.key, required this.copy});

  final BackupHelpCopy copy;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: 0.75,
      child: BullSheetContent(
        title: copy.title,
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BullText(
                copy.losePhysical,
                style: context.bullType.label.copyWith(height: 1.5),
                maxLines: 8,
              ),
              const Gap(32),
              BullText(
                copy.encryptedVault,
                style: context.bullType.label.copyWith(height: 1.5),
                maxLines: 16,
              ),
              const Gap(12),
              RichText(
                text: TextSpan(
                  style: context.bullType.body,
                  children: [
                    TextSpan(
                      text: copy.physicalRecommendation,
                      style: context.bullType.caption.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextSpan(
                      text: copy.physicalRecommendationText,
                      style: context.bullType.caption,
                    ),
                  ],
                ),
              ),
              const Gap(12),
              RichText(
                text: TextSpan(
                  style: context.bullType.body,
                  children: [
                    TextSpan(
                      text: copy.encryptedRecommendation,
                      style: context.bullType.caption.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextSpan(
                      text: copy.encryptedRecommendationText,
                      style: context.bullType.caption,
                    ),
                  ],
                ),
              ),
              const Gap(12),
              BullText(
                copy.moreInfo,
                style: context.bullType.label.copyWith(height: 1.5),
              ),
              const Gap(20),
            ],
          ),
        ),
      ),
    );
  }
}
