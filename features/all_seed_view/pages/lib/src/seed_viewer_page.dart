import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/all_seed_view_localizations.dart';

/// The locked-down presentation shell. Any revealed content and its privacy
/// lifecycle are owned by the app and are not part of the preview.
class SeedViewerPage extends StatelessWidget {
  /// Presents a standardised confirmation sheet for seed viewer warnings and
  /// destructive actions.
  static Future<bool> showConfirmSheet({
    required BuildContext context,
    required String title,
    required String message,
    required String cancelLabel,
    required String confirmLabel,
  }) => BullConfirmSheet.show(
    context: context,
    title: title,
    message: message,
    cancelLabel: cancelLabel,
    confirmLabel: confirmLabel,
  );

  static Future<bool> showRevealWarning(BuildContext context) {
    final copy = AllSeedViewLocalizations.of(context);
    return showConfirmSheet(
      context: context,
      title: copy.allSeedViewSecurityWarningTitle,
      message: copy.allSeedViewSecurityWarningMessage,
      cancelLabel: copy.cancel,
      confirmLabel: copy.allSeedViewIUnderstandButton,
    );
  }

  const SeedViewerPage({
    super.key,
    this.loading = false,
    this.fetchError,
    this.empty = false,
    this.unreadableEntries = 0,
    this.onReveal,
    this.onBack,
    this.revealedContent,
  });

  final bool loading;
  final String? fetchError;
  final bool empty;
  final int unreadableEntries;
  final VoidCallback? onReveal;
  final VoidCallback? onBack;
  final Widget? revealedContent;

  @override
  Widget build(BuildContext context) => BullScaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(
        onBack: onBack,
        title: AllSeedViewLocalizations.of(context).allSeedViewTitle,
      ),
    ),
    body: _body(context),
  );

  Widget _body(BuildContext context) {
    final copy = AllSeedViewLocalizations.of(context);
    if (loading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const BullFadingLinearProgress(trigger: true),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(BullSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BullMnemonicWordsShimmer(),
                    const Gap(BullSpacing.md),
                    BullText(
                      copy.allSeedViewLoadingMessage,
                      style: context.bullType.body,
                      color: context.bull.onSurface.withValues(alpha: 0.7),
                      textAlign: .center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (fetchError case final message?) {
      return Center(
        child: BullText(
          message,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          color: context.bull.error,
        ),
      );
    }
    if (empty) {
      final unreadable = unreadableEntries > 0;
      final message = unreadable
          ? copy.allSeedViewUnreadableEntries(unreadableEntries)
          : copy.allSeedViewNoSeedsFound;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: BullText(
            message,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
            color: unreadable ? context.bull.error : context.bull.onSurface,
            textAlign: .center,
            maxLines: 3,
          ),
        ),
      );
    }
    if (revealedContent case final content?) return content;
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: BullIcon(
                BullIcons.visibilityOff,
                size: 72,
                color: context.bull.onSurface.withValues(alpha: 0.3),
              ),
            ),
          ),
          if (onReveal != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.sm,
                BullSpacing.page,
                BullSpacing.lg,
              ),
              child: BullButton.primary(
                label: copy.allSeedViewShowSeedsButton,
                uppercase: true,
                onPressed: onReveal,
              ),
            ),
        ],
      ),
    );
  }
}
