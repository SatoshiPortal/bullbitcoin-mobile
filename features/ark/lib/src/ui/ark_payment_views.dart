import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../presentation/ark_l10n.dart';

import 'package:bull_ui/pages.dart';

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
    required this.details,
    required this.status,
  });

  final String title;
  final bool showingStatus;

  /// Called with the requested view: true for the status.
  final ValueChanged<bool> onShowingStatus;

  /// The details page's back: returns to the status, never closes the flow.
  final VoidCallback detailsBack;

  /// The rows of the details, as the review's own.
  final List<Widget> details;
  final Widget status;

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return PopScope(
      canPop: showingStatus,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) detailsBack();
      },
      child: BullPaymentViews(
        showingStatus: showingStatus,
        switcher: BullPaymentViewSwitch(
          showingStatus: showingStatus,
          statusLabel: l10n.paymentViewStatus,
          detailsLabel: l10n.paymentViewDetails,
          semanticsLabel: l10n.paymentViewsLabel,
          onStatus: () => onShowingStatus(true),
          onDetails: () => onShowingStatus(false),
        ),
        views: IndexedStack(
          sizing: StackFit.expand,
          index: showingStatus ? 0 : 1,
          children: [
            // A hidden view must not tick: its scene stops animating.
            TickerMode(enabled: showingStatus, child: status),
            TickerMode(enabled: !showingStatus, child: _details(context)),
          ],
        ),
      ),
    );
  }

  Widget _details(BuildContext context) {
    final rows = details;
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: title, onBack: detailsBack),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.lg,
                  BullSpacing.md,
                  BullSpacing.lg,
                  BullSpacing.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [ArkReviewFacts(children: rows)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
