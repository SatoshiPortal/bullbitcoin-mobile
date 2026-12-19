import 'dart:ui' show PlatformDispatcher;

import 'package:bull_logger/bull_logger.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullButton,
        BullGlyph,
        BullGlyphShape,
        BullGuidanceBlock,
        BullListGroup,
        BullListRow,
        BullListRowDensity,
        BullPageShell,
        BullPickerItem,
        BullPickerMenu,
        BullSheetContent,
        BullShapesX,
        BullSizes,
        BullSnackBar,
        BullSpacing,
        BullSupportButton,
        BullThemeX,
        BullTypographyX,
        BullUiLocalizations,
        Gap;
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart' show Language;
import 'package:startup/generated/l10n/startup_localizations.dart';

class AppInitErrorView extends StatefulWidget {
  const AppInitErrorView({
    super.key,
    required this.error,
    this.onRetry,
    this.onMachineTranslationSelected,
    this.extraLocalizations = const [],
  });

  final Object error;
  final VoidCallback? onRetry;
  final void Function(BuildContext)? onMachineTranslationSelected;
  final List<LocalizationsDelegate<dynamic>> extraLocalizations;

  @override
  State<AppInitErrorView> createState() => _AppInitErrorViewState();
}

class _AppInitErrorViewState extends State<AppInitErrorView> {
  Language _language = _platformLanguage();
  bool _retrying = false;

  @override
  void didUpdateWidget(covariant AppInitErrorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onRetry != widget.onRetry) _retrying = false;
  }

  void _retry(VoidCallback retry) {
    if (_retrying) return;
    setState(() => _retrying = true);
    retry();
  }

  static Language _platformLanguage() {
    final locale = PlatformDispatcher.instance.locale;
    return Language.fromLocaleTags(
      languageCode: locale.languageCode,
      countryCode: locale.countryCode,
      scriptCode: locale.scriptCode,
    );
  }

  Future<void> _shareLogs(
    BuildContext context,
    StartupLocalizations loc,
  ) async {
    try {
      final logs = await readLogsForSharing();
      await shareLogsAsFile(logs);
    } catch (e) {
      log.severe(
        message: 'Failed to share logs',
        error: e,
        trace: StackTrace.current,
      );
      if (!context.mounted) return;
      BullSnackBar.show(
        context,
        message: loc.errorSharingLogsMessage(e.toString()),
      );
    }
  }

  Future<void> _exportLogs(
    BuildContext context,
    StartupLocalizations loc,
  ) async {
    try {
      final logs = await readLogsForSharing();
      final saved = await exportLogsAsFile(logs);
      if (!context.mounted) return;
      if (saved) {
        BullSnackBar.show(context, message: loc.logsExportedMessage);
      }
    } catch (e) {
      log.severe(
        message: 'Failed to export logs',
        error: e,
        trace: StackTrace.current,
      );
      if (!context.mounted) return;
      BullSnackBar.show(context, message: loc.logsExportFailedMessage);
    }
  }

  Future<void> _deleteLogs(
    BuildContext context,
    StartupLocalizations loc,
  ) async {
    await log.deleteLogs();
    if (!context.mounted) return;
    BullSnackBar.show(context, message: loc.logsDeletedMessage);
  }

  @override
  Widget build(BuildContext context) {
    final locale = Locale.fromSubtags(
      languageCode: _language.languageCode,
      scriptCode: _language.scriptCode,
      countryCode: _language.countryCode,
    );
    final loc = lookupStartupLocalizations(locale);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeData(AppThemeType.dark),
      locale: locale,
      localizationsDelegates: [
        StartupLocalizations.delegate,
        BullUiLocalizations.delegate,
        ...widget.extraLocalizations,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: StartupLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          // Seed Device.screen so TranslationWarningBottomSheet
          // (which read it synchronously) work on this pre-init screen.
          Device.init(context);
          final retry = widget.onRetry;
          return BullPageShell(
            scrollable: false,
            bodyPadding: const EdgeInsetsDirectional.fromSTEB(
              BullSpacing.page,
              BullSpacing.xxs,
              BullSpacing.page,
              BullSpacing.xs,
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        label: loc.appInitErrorTitle,
                        excludeSemantics: true,
                        child: Padding(
                          // Match the prototype's optical baseline without
                          // moving the language control or the row.
                          padding: const EdgeInsets.only(top: BullSpacing.xxs),
                          child: Text(
                            loc.appInitErrorTitle.toUpperCase(),
                            style: context.bullType.compactHeading,
                          ),
                        ),
                      ),
                    ),
                    const Gap(BullSpacing.sm),
                    _ErrorLanguageChip(
                      value: _language,
                      onChanged: (lang) {
                        setState(() => _language = lang);
                        if (lang.isMachineTranslated) {
                          widget.onMachineTranslationSelected?.call(context);
                        }
                      },
                    ),
                  ],
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Gap(BullSpacing.md + BullSpacing.xxs),
                            BullGuidanceBlock(
                              icon: Icons.shield_outlined,
                              title: loc.appInitErrorHasBackupTitle,
                              message: loc.appInitErrorHasBackupMessage,
                            ),
                            const Gap(BullSpacing.lg),
                            Divider(
                              height: BullSizes.borderHairline,
                              thickness: BullSizes.borderHairline,
                              color: context.bull.outlineVariant,
                            ),
                            const Gap(BullSpacing.lg + BullSpacing.xxs),
                            BullGuidanceBlock(
                              icon: Icons.help_outline,
                              title: loc.appInitErrorNoBackupTitle,
                              message: loc.appInitErrorNoBackupMessage,
                            ),
                            const Gap(BullSpacing.md),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            footerActions: [
              if (retry != null) ...[
                BullButton.primary(
                  label: loc.retry,
                  uppercase: true,
                  onPressed: _retrying ? null : () => _retry(retry),
                ),
                BullSupportButton.secondary(
                  label: loc.appInitErrorContactSupportButton,
                ),
              ] else
                BullSupportButton.primary(
                  label: loc.appInitErrorContactSupportButton,
                ),
              BullButton.secondary(
                label: loc.appInitErrorShareLogsButton,
                uppercase: true,
                onPressed: () => _shareLogs(context, loc),
              ),
              BullButton.ghost(
                label: loc.appInitErrorMoreOptionsButton,
                height: BullSizes.touchTarget,
                uppercase: true,
                onPressed: () => _showMoreOptions(context, loc),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showMoreOptions(
    BuildContext context,
    StartupLocalizations loc,
  ) {
    // Log actions run on the page context, which outlives the sheet, so their
    // snackbars still show once the sheet has closed.
    void runAfterClose(
      BuildContext sheetContext,
      Future<void> Function(BuildContext, StartupLocalizations) action,
    ) {
      Navigator.of(sheetContext).pop();
      action(context, loc);
    }

    return BullBottomSheet.show<void>(
      context: context,
      child: Builder(
        builder: (sheetContext) => _LogsSheet(
          title: loc.appInitErrorLogsSheetTitle,
          error: widget.error,
          exportLabel: loc.appInitErrorExportLogsButton,
          exportCaption: loc.appInitErrorExportLogsSubtitle,
          deleteLabel: loc.deleteLogsTitle,
          detailsLabel: loc.appInitErrorDetailsToggle,
          onExport: () => runAfterClose(sheetContext, _exportLogs),
          onDelete: () => runAfterClose(sheetContext, _deleteLogs),
        ),
      ),
    );
  }
}

/// The pre-init picker uses bar typography without restyling Settings.
class _ErrorLanguageChip extends StatelessWidget {
  const _ErrorLanguageChip({required this.value, required this.onChanged});

  final Language value;
  final ValueChanged<Language> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      label: value.label,
      button: true,
      child: BullPickerMenu<Language>(
        tooltip: StartupLocalizations.of(context).startupLanguageTitle,
        items: [
          for (final language in Language.values)
            BullPickerItem(value: language, label: language.label),
        ],
        value: value,
        onChanged: onChanged,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: BullSizes.touchTarget,
            minHeight: BullSizes.touchTarget,
          ),
          child: Padding(
            // Align the ink with the prototype without shifting the hit area.
            padding: const EdgeInsets.only(top: BullSpacing.xxs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.3,
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      value.label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.eyebrow.copyWith(
                        color: colors.primaryText,
                      ),
                    ),
                  ),
                ),
                const Gap(6),
                BullGlyph(
                  BullGlyphShape.chevronDown,
                  size: 14,
                  color: colors.primaryText,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LogsSheet extends StatefulWidget {
  const _LogsSheet({
    required this.title,
    required this.error,
    required this.exportLabel,
    required this.exportCaption,
    required this.deleteLabel,
    required this.detailsLabel,
    required this.onExport,
    required this.onDelete,
  });

  final String title;
  final Object error;
  final String exportLabel;
  final String exportCaption;
  final String deleteLabel;
  final String detailsLabel;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  State<_LogsSheet> createState() => _LogsSheetState();
}

class _LogsSheetState extends State<_LogsSheet> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullSheetContent(
      title: widget.title,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullListGroup(
            children: [
              BullListRow(
                icon: Icons.file_download_outlined,
                title: widget.exportLabel,
                subtitle: widget.exportCaption,
                density: BullListRowDensity.compact,
                showChevron: false,
                onTap: widget.onExport,
              ),
              BullListRow(
                icon: Icons.delete_outline,
                title: widget.deleteLabel,
                density: BullListRowDensity.compact,
                showChevron: false,
                onTap: widget.onDelete,
              ),
              Semantics(
                expanded: _showDetails,
                child: BullListRow(
                  icon: Icons.info_outline,
                  title: widget.detailsLabel,
                  density: BullListRowDensity.compact,
                  showChevron: false,
                  onTap: () => setState(() => _showDetails = !_showDetails),
                ),
              ),
            ],
          ),
          if (_showDetails) ...[
            const Gap(BullSpacing.xs),
            Container(
              padding: const EdgeInsets.all(BullSpacing.sm),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(context.bullShapes.card),
                border: Border.all(
                  color: colors.outlineVariant,
                  width: BullSizes.borderHairline,
                ),
              ),
              child: SelectableText(
                widget.error.toString(),
                style: context.bullType.caption.copyWith(
                  fontFamily: 'monospace',
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
