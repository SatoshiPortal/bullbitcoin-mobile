import 'dart:async';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';

import 'post_apocalypse.dart';
import 'post_apocalypse_backup_source.dart';
import 'post_apocalypse_default_receive.dart';
import 'post_apocalypse_l10n.dart';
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

/// Post-Apocalypse wallet settings controls.
class PostApocalypseSettingsBody extends StatefulWidget {
  const PostApocalypseSettingsBody({
    super.key,
    required this.apocalypse,
    required this.defaultReceive,
    this.facade,
    this.backupSource,
    this.activeEnvironment,
  });

  final Apocalypse apocalypse;
  final PostApocalypseDefaultReceive defaultReceive;
  final PostApocalypse? facade;
  final PostApocalypseBackupSource? backupSource;
  final ActiveEnvironmentReader? activeEnvironment;

  @override
  State<PostApocalypseSettingsBody> createState() =>
      _PostApocalypseSettingsBodyState();
}

class _PostApocalypseSettingsBodyState
    extends State<PostApocalypseSettingsBody> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.defaultReceive.refresh());
  }

  Future<void> _setDefaultReceive(bool value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.defaultReceive.setEnabled(value);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: widget.defaultReceive.enabled,
          builder: (context, enabled, _) => MergeSemantics(
            child: BullSettingsEntryItem(
              icon: Icons.arrow_downward,
              title: context.paLoc.receiveHereByDefault,
              trailing: BullSwitch(
                value: enabled,
                onChanged: _busy ? null : _setDefaultReceive,
              ),
            ),
          ),
        ),
        Localizations.override(
          context: context,
          delegates: const [apocalypseLocalizationsDelegate],
          child: ApocalypseModeSwitch(apocalypse: widget.apocalypse),
        ),
        if ((widget.facade, widget.backupSource, widget.activeEnvironment)
            case (final pa?, final source?, final env?))
          LowerFeesTakeoverRow(
            facade: pa,
            source: source,
            activeEnvironment: env,
          ),
      ],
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
