import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart';

import 'post_apocalypse.dart';
import 'post_apocalypse_backup_source.dart';
import 'takeover_fees_sheet.dart';

/// Shared page frame with top bar, semantic heading, and optional footer bar.
class PostApocalypseScaffold extends StatelessWidget {
  const PostApocalypseScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actionIcon,
    this.actionTooltip,
    this.onAction,
    this.bottomNavigationBar,
  });

  final String title;
  final Widget body;
  final IconData? actionIcon;
  final String? actionTooltip;
  final VoidCallback? onAction;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) => BullScaffold(
    backgroundColor: context.bull.background,
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(
              top: BullSpacing.lg,
              bottom: BullSpacing.sm,
            ),
            child: BullTopBar(
              title: title,
              titleWidget: Semantics(
                header: true,
                child: BullText(title, role: BullTextRole.subtitle),
              ),
              onBack: context.canPop() ? () => context.pop() : null,
              actionIcon: actionIcon,
              actionTooltip: actionTooltip,
              onAction: onAction,
            ),
          ),
          Expanded(child: body),
        ],
      ),
    ),
    bottomNavigationBar: bottomNavigationBar,
  );
}

/// Wraps [apocalypseLocalizationsDelegate] around [ApocalypseModeSwitch].
class PostApocalypseSettingsBody extends StatelessWidget {
  const PostApocalypseSettingsBody({
    super.key,
    required this.apocalypse,
    this.facade,
    this.backupSource,
    this.activeEnvironment,
  });

  final Apocalypse apocalypse;
  final PostApocalypse? facade;
  final PostApocalypseBackupSource? backupSource;
  final ActiveEnvironmentReader? activeEnvironment;

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    delegates: const [apocalypseLocalizationsDelegate],
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          ApocalypseModeSwitch(apocalypse: apocalypse),
          if ((facade, backupSource, activeEnvironment) case (
            final pa?,
            final source?,
            final env?,
          ))
            LowerFeesTakeoverRow(
              facade: pa,
              source: source,
              activeEnvironment: env,
            ),
        ],
      ),
    ),
  );
}

/// Centered error text styled with the theme's error colour.
class PostApocalypseErrorText extends StatelessWidget {
  const PostApocalypseErrorText(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => BullText(
    message,
    style: context.bullType.body.copyWith(color: context.bull.error),
    textAlign: .center,
  );
}
