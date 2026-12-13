import 'dart:ui' show PlatformDispatcher;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullGuidanceBlock,
        BullPageShell,
        BullSpacing,
        BullSupportButton,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart' show Language;
import 'package:startup/generated/l10n/startup_localizations.dart';

/// Blocks startup when the wallet storage cannot be read.
///
/// Offers no action that touches the data: retry, support and quit only.
class InventoryUnreadableView extends StatefulWidget {
  const InventoryUnreadableView({
    super.key,
    required this.onRetry,
    required this.onQuit,
    this.extraLocalizations = const [],
  });

  final VoidCallback onRetry;
  final VoidCallback onQuit;
  final List<LocalizationsDelegate<dynamic>> extraLocalizations;

  @override
  State<InventoryUnreadableView> createState() =>
      _InventoryUnreadableViewState();
}

class _InventoryUnreadableViewState extends State<InventoryUnreadableView> {
  bool _retrying = false;

  @override
  void didUpdateWidget(covariant InventoryUnreadableView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onRetry != widget.onRetry) _retrying = false;
  }

  // The caller completes a one-shot future: a second call would throw.
  void _retry() {
    if (_retrying) return;
    setState(() => _retrying = true);
    widget.onRetry();
  }

  @override
  Widget build(BuildContext context) {
    final platform = PlatformDispatcher.instance.locale;
    final language = Language.fromLocaleTags(
      languageCode: platform.languageCode,
      countryCode: platform.countryCode,
      scriptCode: platform.scriptCode,
    );
    final locale = Locale.fromSubtags(
      languageCode: language.languageCode,
      scriptCode: language.scriptCode,
      countryCode: language.countryCode,
    );
    final loc = lookupStartupLocalizations(locale);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeData(AppThemeType.dark),
      locale: locale,
      localizationsDelegates: [
        StartupLocalizations.delegate,
        ...widget.extraLocalizations,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: StartupLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => BullPageShell(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Gap(BullSpacing.xxl + BullSpacing.xxs),
              BullGuidanceBlock(
                icon: Icons.warning_amber_outlined,
                title: loc.inventoryUnreadableTitle,
                message: loc.inventoryUnreadableExplanation,
                messageGap: BullSpacing.xs,
              ),
              const Gap(BullSpacing.xs),
              Text(
                loc.inventoryUnreadableNextSteps,
                style: context.bullType.body.copyWith(
                  color: context.bull.textSecondary,
                ),
              ),
              const Gap(BullSpacing.md),
            ],
          ),
          footerActions: [
            BullButton.primary(
              label: loc.retry,
              uppercase: true,
              onPressed: _retrying ? null : _retry,
            ),
            BullSupportButton.secondary(
              label: loc.appInitErrorContactSupportButton,
            ),
            BullButton.ghost(
              label: loc.inventoryUnreadableQuitButton,
              uppercase: true,
              onPressed: widget.onQuit,
            ),
          ],
        ),
      ),
    );
  }
}
