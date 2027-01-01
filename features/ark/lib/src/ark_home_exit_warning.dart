import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, ValueListenableBuilder;

import 'ark_foreground_host.dart';
import 'ark_home_observation.dart';
import 'domain/ark_exit_groups.dart';
import 'presentation/ark_exit_l10n.dart';
import 'public/ark_navigation.dart';

/// Gives home the emergency exits of [host]: its warning while one needs the user, else a notice for each that is under way.
class ArkHomeExits extends StatelessWidget {
  final ArkForegroundHost? host;
  final Widget Function(
    BuildContext context,
    Widget? warning,
    List<Widget> notices,
  )
  builder;
  const ArkHomeExits({super.key, required this.host, required this.builder});

  @override
  Widget build(BuildContext context) {
    final host = this.host;
    if (host == null) return builder(context, null, const []);
    return ArkHomeObservation(
      host: host,
      builder: (context, snapshot) => ValueListenableBuilder(
        valueListenable: host.exitAttention,
        builder: (context, account, _) => account != null
            ? builder(context, _ExitWarning(account: account), const [])
            : builder(
                context,
                null,
                snapshot == null ? const [] : arkExitNotices(snapshot),
              ),
      ),
    );
  }
}

/// A notice for each exit of [snapshot] that is under way.
List<Widget> arkExitNotices(ArkSnapshot snapshot) => [
  for (final (:exit, vtxos: _) in arkExitGroups(snapshot))
    if (const {
      ArkExitStatus.pending,
      ArkExitStatus.claimable,
      ArkExitStatus.submitted,
    }.contains(exit.status))
      ArkHomeExitNotice(
        key: ValueKey(exit.id),
        account: snapshot.account,
        exit: exit,
      ),
];

/// An exit under way, shown on home as a swap in progress is: its amount and the step it is at.
class ArkHomeExitNotice extends StatelessWidget {
  final ArkAccountId account;
  final ArkExit exit;
  const ArkHomeExitNotice({
    super.key,
    required this.account,
    required this.exit,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return BullHomeNotice(
      icon: Icons.arrow_upward,
      headline: BullAmount.signedSats(
        exit.amount.value.toInt(),
        interactive: false,
      ),
      status: l10n.exits,
      detail: arkExitNow(l10n, exit)?.title ?? '',
      onTap: () => ArkNavigation.exits(context, account, exit: exit.id),
    );
  }
}

class _ExitWarning extends StatelessWidget {
  final ArkAccountId account;
  const _ExitWarning({required this.account});

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return BullInfoCard(
      title: l10n.exitAttentionTitle,
      description: l10n.exitAttentionBody,
      tagColor: context.bull.error,
      bgColor: context.bull.errorContainer,
      onTap: () => ArkNavigation.exits(context, account),
    );
  }
}
