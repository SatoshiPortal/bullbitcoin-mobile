import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icon, Icons;

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_account_info_page.dart';
import 'exchange_settings_page.dart';

/// The signed-in account and the settings available to it.
final class ExchangeAccountOverviewPage extends StatelessWidget {
  final ExchangeAccountInfo? info;
  final bool loading;
  final bool logOutFailed;
  final List<ExchangeSettingsEntry> rows;
  final VoidCallback onBack;
  final VoidCallback? onProfile;
  final VoidCallback? onLogOut;

  const ExchangeAccountOverviewPage({
    this.info,
    this.loading = false,
    this.logOutFailed = false,
    required this.rows,
    required this.onBack,
    this.onProfile,
    this.onLogOut,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullPageShell(
      title: loc.exchangeAccountTitle,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _profile(context, loc),
          const Gap(BullSpacing.xs),
          BullListGroup(
            children: [
              for (final row in rows)
                BullListRow(
                  icon: row.icon,
                  title: row.label,
                  showChevron: true,
                  onTap: row.onTap,
                ),
            ],
          ),
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (logOutFailed) ...[
            Text(
              loc.settingsErrorSavingSetting,
              textAlign: TextAlign.center,
              style: context.bullType.caption.copyWith(
                color: context.bull.error,
              ),
            ),
            const Gap(BullSpacing.xs),
          ],
          if (onLogOut case final logOut?)
            BullTextLink(
              text: loc.exchangeLogOut,
              bold: true,
              textAlign: TextAlign.center,
              onTap: logOut,
            ),
        ],
      ),
    );
  }

  Widget _profile(BuildContext context, ExchangeLocalizations loc) {
    final colors = context.bull;
    final avatar = Container(
      width: BullSizes.touchTarget,
      height: BullSizes.touchTarget,
      color: colors.surfaceContainer,
      alignment: Alignment.center,
      child: Icon(Icons.person_outline, color: colors.text),
    );
    final account = info;
    if (account == null && loading) {
      return Semantics(
        label: loc.detailsLoading,
        liveRegion: true,
        child: ExcludeSemantics(
          child: SizedBox(
            height: BullSizes.rowTall,
            child: Row(
              children: [
                avatar,
                const Gap(BullSpacing.sm + BullSpacing.xs),
                const Expanded(child: BullShimmerLine(height: 16, width: 160)),
              ],
            ),
          ),
        ),
      );
    }
    final name = account == null
        ? ''
        : '${account.firstName} ${account.lastName}'.trim();
    return BullListRow(
      leading: avatar,
      title: name.isEmpty ? loc.exchangeAccountInfoTitle : name,
      subtitle: account == null
          ? null
          : loc.exchangeAccountUserNumber(account.userNumber),
      density: BullListRowDensity.tall,
      trailing: account == null
          ? null
          : _verificationPill(context, loc, account.verification),
      showChevron: true,
      onTap: onProfile,
    );
  }

  Widget _verificationPill(
    BuildContext context,
    ExchangeLocalizations loc,
    ExchangeVerificationLevel level,
  ) {
    final colors = context.bull;
    final label = switch (level) {
      ExchangeVerificationLevel.identityVerified => loc.exchangeAccountVerified,
      ExchangeVerificationLevel.light => loc.exchangeKycLevelLight,
      ExchangeVerificationLevel.limited => loc.exchangeKycLevelLimited,
      ExchangeVerificationLevel.notVerified => level.label(loc),
    };
    final tone = level.tone;
    final background = switch (tone) {
      BullStatusTone.success => colors.successContainer,
      BullStatusTone.warning => colors.warningContainer,
      BullStatusTone.error => colors.errorContainer,
      BullStatusTone.neutral => colors.surfaceContainer,
    };
    return BullBadge(
      label: label,
      uppercase: true,
      background: background,
      foreground: tone.textColor(context),
    );
  }
}
