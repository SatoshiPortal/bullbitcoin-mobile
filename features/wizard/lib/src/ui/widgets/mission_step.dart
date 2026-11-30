import 'package:bull_ui/app_theme.dart';
import 'package:wizard/src/wizard_localizations_context.dart';
import 'package:wizard/src/ui/wizard_page.dart';
import 'package:wizard/src/ui/widgets/wizard_step_layout.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullText, BullTypographyX, BullSettingsEntryItem, BullSwitch;
import 'package:settings/settings.dart' show StatisticsConsentSwitch;

class MissionStep extends StatelessWidget {
  const MissionStep({
    super.key,
    required this.reporting,
    required this.onReportingChanged,
  });
  final bool reporting;
  final ValueChanged<bool> onReportingChanged;

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final bodyStyle = context.bullType.body.copyWith(
      color: context.appColors.onSurfaceVariant,
      height: 1.4,
    );
    final vGapMd = Device.screen.height * 0.018;
    final vGapLg = Device.screen.height * 0.025;
    return WizardStepLayout(
      page: WizardPage.mission,
      title: loc.wizardMissionTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BullText(loc.wizardMissionBody1, style: bodyStyle),
          SizedBox(height: vGapMd),
          BullText(loc.wizardMissionBody2, style: bodyStyle),
          SizedBox(height: vGapLg),
          const StatisticsConsentSwitch(),
          Divider(height: 1, color: context.appColors.border),
          MergeSemantics(
            child: BullSettingsEntryItem(
              icon: Icons.bug_report_outlined,
              contentPadding: EdgeInsets.zero,
              title: loc.wizardSendErrorReports,
              subtitle: loc.wizardSendErrorReportsDescription,
              trailing: BullSwitch(
                value: reporting,
                onChanged: onReportingChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
