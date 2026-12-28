import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart' show ValueListenableBuilder;

import 'ark_foreground_host.dart';
import 'public/ark_navigation.dart';

/// Gives home its notice while an emergency exit of [host] needs the user,
/// else null.
class ArkHomeExitAttention extends StatelessWidget {
  final ArkForegroundHost? host;
  final Widget Function(BuildContext context, Widget? warning) builder;
  const ArkHomeExitAttention({
    super.key,
    required this.host,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) => switch (host) {
    final host? => ValueListenableBuilder(
      valueListenable: host.exitAttention,
      builder: (context, account, _) => builder(
        context,
        account == null ? null : _ExitWarning(account: account),
      ),
    ),
    null => builder(context, null),
  };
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
