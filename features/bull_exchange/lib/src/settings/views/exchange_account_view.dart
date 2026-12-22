import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart' show ExchangeDisableSheet;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' show Icon, Icons, Navigator;

import '../../exchange_l10n.dart';
import '../domain/entities/account_info.dart';
import '../presentation/account_info_cubit.dart';
import '../presentation/account_info_state.dart';
import '../presentation/exchange_access_settings_bloc.dart';
import '../presentation/exchange_access_settings_machine.dart';
import '../presentation/exchange_settings_copy.dart';
import 'account_info_view.dart' show exchangeVerification;
import 'exchange_settings_view.dart'
    show exchangeSettingsIconOf, openExchangeSettingsItem;

/// Prototype `ex-account`: who is signed in, the account's screens, and
/// Log out. Opened from the person icon on the Exchange home.
class ExchangeAccountView extends StatefulWidget {
  final Future<void> Function() onOpenRecipients;
  final Future<void> Function() onOpenTransactions;
  final Future<void> Function() onOpenDefaultWallets;

  /// Leaves the account once it is signed out.
  final VoidCallback onLoggedOut;

  const ExchangeAccountView({
    required this.onOpenRecipients,
    required this.onOpenTransactions,
    required this.onOpenDefaultWallets,
    required this.onLoggedOut,
    super.key,
  });

  /// The rows, in the prototype's order.
  static const items = [
    ExchangeSettingsItem.security,
    ExchangeSettingsItem.recipients,
    ExchangeSettingsItem.transactions,
    ExchangeSettingsItem.defaultWallets,
    ExchangeSettingsItem.preferences,
    ExchangeSettingsItem.secureUpload,
    ExchangeSettingsItem.statistics,
    ExchangeSettingsItem.referrals,
  ];

  @override
  State<ExchangeAccountView> createState() => _ExchangeAccountViewState();
}

class _ExchangeAccountViewState extends State<ExchangeAccountView> {
  bool _opening = false;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    unawaited(context.read<AccountInfoCubit>().loadAccountInfo());
  }

  Future<void> _open(ExchangeSettingsItem item) async {
    if (_opening) return;
    _opening = true;
    try {
      await openExchangeSettingsItem(
        context,
        item,
        recipients: widget.onOpenRecipients,
        transactions: widget.onOpenTransactions,
        defaultWallets: widget.onOpenDefaultWallets,
      );
    } finally {
      _opening = false;
    }
  }

  Future<void> _confirmLogOut() async {
    if (_confirming) return;
    final bloc = context.read<ExchangeAccessSettingsBloc>();
    final loc = context.loc;
    _confirming = true;
    try {
      final confirmed = await ExchangeDisableSheet.show(
        context,
        title: loc.exchangeLogOutTitle,
        message: loc.exchangeLogOutBody,
        cancel: loc.cancel,
        turnOff: loc.exchangeLogOut,
      );
      if (confirmed == true && mounted && !bloc.isClosed) {
        bloc.add(const AccessSettingsSignOutRequested());
      }
    } finally {
      _confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final access = context.watch<ExchangeAccessSettingsBloc>().state;
    final busy = access is AccessSettingsWorking;
    final logOutFailed =
        access is AccessSettingsFailed &&
        access.attempt == ExchangeAccessAttempt.signOut;
    return BlocListener<
      ExchangeAccessSettingsBloc,
      ExchangeAccessSettingsState
    >(
      listenWhen: (_, next) =>
          next is AccessSettingsSucceeded &&
          next.attempt == ExchangeAccessAttempt.signOut,
      listener: (_, _) => widget.onLoggedOut(),
      child: BullPageShell(
        title: context.kitLoc.exchangeAccountTitle,
        onBack: () => Navigator.of(context).pop(),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Profile(
              state: context.watch<AccountInfoCubit>().state,
              onTap: busy
                  ? null
                  : () => unawaited(_open(ExchangeSettingsItem.information)),
            ),
            const Gap(BullSpacing.xs),
            BullListGroup(
              children: [
                for (final item in ExchangeAccountView.items)
                  // The settings hub's row: standard density.
                  BullListRow(
                    icon: exchangeSettingsIconOf(item),
                    title: item.title(loc, context.kitLoc),
                    showChevron: true,
                    onTap: busy ? null : () => unawaited(_open(item)),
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
            BullTextLink(
              text: loc.exchangeLogOut,
              bold: true,
              textAlign: TextAlign.center,
              onTap: () {
                if (!busy) unawaited(_confirmLogOut());
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The signed-in person: name, user number and verification, opening
/// Account information.
class _Profile extends StatelessWidget {
  final AccountInfoState state;
  final VoidCallback? onTap;

  const _Profile({required this.state, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final avatar = Container(
      width: BullSizes.touchTarget,
      height: BullSizes.touchTarget,
      color: colors.surfaceContainer,
      alignment: Alignment.center,
      child: Icon(Icons.person_outline, color: colors.text),
    );
    final info = state.accountInfo;
    if (info == null && state.isLoading) {
      return Semantics(
        label: context.loc.detailsLoading,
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
    final name = info == null
        ? context.kitLoc.exchangeAccountInfoTitle
        : '${info.firstName} ${info.lastName}'.trim();
    return BullListRow(
      leading: avatar,
      title: name.isEmpty ? context.kitLoc.exchangeAccountInfoTitle : name,
      subtitle: info == null
          ? null
          : context.loc.exchangeAccountUserNumber(info.userNumber.toString()),
      density: BullListRowDensity.tall,
      trailing: info == null ? null : _VerificationPill(info.verificationLevel),
      showChevron: true,
      onTap: onTap,
    );
  }
}

class _VerificationPill extends StatelessWidget {
  final VerificationLevel level;

  const _VerificationPill(this.level);

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final colors = context.bull;
    final label = switch (level) {
      VerificationLevel.identityVerified => loc.exchangeAccountVerified,
      VerificationLevel.light => loc.exchangeKycLevelLight,
      VerificationLevel.limited => loc.exchangeKycLevelLimited,
      VerificationLevel.notVerified =>
        context.kitLoc.exchangeAccountInfoVerificationNotVerified,
    };
    final tone = exchangeVerification(level).tone;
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
