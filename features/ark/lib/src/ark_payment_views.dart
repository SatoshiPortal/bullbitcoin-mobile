import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The Status | Details frame of a sent Ark payment or Board, as the emergency
/// exit screen has: the payment animation is the status, and the facts the
/// review showed are the details. The two views share one back handler; the
/// details page's own back returns to the status.
class ArkPaymentViews extends StatelessWidget {
  const ArkPaymentViews({
    super.key,
    required this.title,
    required this.showingStatus,
    required this.onShowingStatus,
    required this.detailsBack,
    this.onClose,
    required this.details,
    required this.status,
    this.hero,
    this.detailsPage,
  });

  final String title;
  final bool showingStatus;

  /// Called with the requested view: true for the status.
  final ValueChanged<bool> onShowingStatus;

  /// The details page's back: returns to the status, never closes the flow.
  final VoidCallback detailsBack;

  /// Leaves the whole flow on back from the status: the form behind it would send the same again. Without it the status answers back itself, as the finished screen does.
  final VoidCallback? onClose;

  /// The rows of the details, as the review's own.
  final List<Widget> details;
  final Widget status;
  final Widget? hero;

  /// The payment's own details page, instead of [details] in this frame. It answers back itself.
  final Widget? detailsPage;

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final close = onClose;
    return PopScope(
      canPop: showingStatus && close == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || (!showingStatus && detailsPage != null)) return;
        (showingStatus ? close : detailsBack)?.call();
      },
      child: IndexedStack(
        sizing: StackFit.expand,
        index: showingStatus ? 0 : 1,
        children: [
          // A hidden view must not tick: its scene stops animating.
          TickerMode(
            enabled: showingStatus,
            child: Column(
              children: [
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeBottom: true,
                    // Hidden, it must not answer back too.
                    child: showingStatus || close != null
                        ? status
                        : const SizedBox.shrink(),
                  ),
                ),
                BullActionBarSurface(
                  onScene: true,
                  child: BullActionStack(
                    primary: BullStackAction(
                      label: l10n.paymentViewDetails,
                      onPressed: () => onShowingStatus(false),
                    ),
                  ),
                ),
              ],
            ),
          ),
          TickerMode(
            enabled: !showingStatus,
            child: switch (detailsPage) {
              // Hidden, it must not answer back.
              final page? => showingStatus ? const SizedBox.shrink() : page,
              null => _details(context),
            },
          ),
        ],
      ),
    );
  }

  Widget _details(BuildContext context) {
    final rows = details;
    return BullPageShell(
      title: title,
      onBack: detailsBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hero case final headline?) ...[
            headline,
            const Gap(BullSpacing.lg),
          ],
          ArkReviewFacts(children: rows),
        ],
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: arkLocalizationsOf(context).paymentViewStatus,
          onPressed: () => onShowingStatus(true),
        ),
      ),
    );
  }
}
