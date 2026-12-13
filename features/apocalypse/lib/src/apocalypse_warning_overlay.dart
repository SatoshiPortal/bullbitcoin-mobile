import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/apocalypse_localizations.dart';

/// Shared sheet column layout for the apocalypse warning overlay and turn-off confirmation sheet.
class ApocalypseSheetContent extends StatelessWidget {
  final String title;
  final List<(double gap, String text)> paragraphs;
  final List<Widget> actions;

  const ApocalypseSheetContent({
    super.key,
    required this.title,
    required this.paragraphs,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: BullText(
                    title,
                    style: context.bullType.subtitle.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    color: colors.onSurface,
                  ),
                ),
                for (final (gap, line) in paragraphs) ...[
                  Gap(gap),
                  BullText(
                    line,
                    style: context.bullType.body,
                    color: colors.onSurface,
                  ),
                ],
              ],
            ),
          ),
        ),
        const Gap(24),
        ...actions,
      ],
    );
  }
}

/// Full-screen blocker sheet shown while quantum apocalypse mode is active.
class ApocalypseWarningOverlay extends StatelessWidget {
  final bool active;
  final bool hasOtherCoins;
  final bool dataBackupEnabled;
  final bool dismissed;
  final VoidCallback onDismiss;
  final VoidCallback onTurnOnDataBackup;
  final VoidCallback? onMigrate;
  final Widget child;

  const ApocalypseWarningOverlay({
    super.key,
    required this.active,
    required this.hasOtherCoins,
    required this.dataBackupEnabled,
    required this.dismissed,
    required this.onDismiss,
    required this.onTurnOnDataBackup,
    this.onMigrate,
    required this.child,
  });

  /// Whether the warning overlay displays for the given mode, balance, and dismissal state.
  static bool shows({
    required bool active,
    required bool hasOtherCoins,
    required bool dismissed,
  }) => active && hasOtherCoins && !dismissed;

  @override
  Widget build(BuildContext context) {
    final show = shows(
      active: active,
      hasOtherCoins: hasOtherCoins,
      dismissed: dismissed,
    );
    final loc = ApocalypseLocalizations.of(context);
    final colors = context.bull;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(excluding: show, child: child),
        if (show)
          Positioned.fill(
            child: Semantics(
              scopesRoute: true,
              explicitChildNodes: true,
              child: Material(
                color: colors.surface.withAlpha(100),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(context.bullShapes.sheet),
                          ),
                        ),
                        child: ApocalypseSheetContent(
                          title: loc.apocalypseWarningTitle,
                          paragraphs: [
                            (16.0, loc.apocalypseWarningSafeBody),
                            (8.0, loc.apocalypseWarningOtherWalletsBody),
                            if (!dataBackupEnabled)
                              (16.0, loc.apocalypseWarningDataBackupBody),
                          ],
                          actions: [
                            if (onMigrate case final migrate?) ...[
                              BullButton.primary(
                                label: loc.apocalypseWarningMigrateButton,
                                onPressed: migrate,
                              ),
                              const Gap(8),
                              BullText(
                                loc.apocalypseWarningMigrateCaption,
                                style: context.bullType.caption,
                                color: colors.textMuted,
                              ),
                              const Gap(12),
                            ],
                            if (!dataBackupEnabled) ...[
                              BullButton.secondary(
                                label: loc.apocalypseWarningDataBackupButton,
                                onPressed: onTurnOnDataBackup,
                              ),
                              const Gap(12),
                            ],
                            BullButton.secondary(
                              label: loc.apocalypseWarningNotNow,
                              onPressed: onDismiss,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
