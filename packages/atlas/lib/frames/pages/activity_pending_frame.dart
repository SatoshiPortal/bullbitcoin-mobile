import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

class ActivityPendingFrame extends StatelessWidget {
  const ActivityPendingFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _PendingFixture(),
  );
}

class _PendingFixture extends StatefulWidget {
  const _PendingFixture();

  @override
  State<_PendingFixture> createState() => _PendingFixtureState();
}

class _PendingFixtureState extends State<_PendingFixture> {
  static const _status = 'Pending in the mempool';
  bool _showingStatus = false;

  @override
  Widget build(BuildContext context) {
    void close() => AtlasLink.back(context, fallbackEntryId: 'activity-list');
    return BullPaymentViews(
      showingStatus: _showingStatus,
      switcher: BullPaymentViewSwitch(
        showingStatus: _showingStatus,
        statusLabel: 'Status',
        detailsLabel: 'Details',
        semanticsLabel: 'Transaction view',
        onStatus: () => setState(() => _showingStatus = true),
        onDetails: () => setState(() => _showingStatus = false),
      ),
      views: _showingStatus
          ? TransactionPaymentStatus(
              data: TransactionPaymentStatusData(
                network: .bitcoin,
                direction: .outgoing,
                phase: .sending,
                progress: BullPaymentProgress(
                  steps: ['Signing', 'Broadcasted', 'Confirmed'],
                  completed: 1,
                  sentStep: 1,
                  currentState: .broadcast,
                ),
                status: _status,
              ),
              onClose: close,
            )
          : _details(context, close),
    );
  }

  Widget _details(BuildContext context, VoidCallback close) =>
      PendingTransactionPage(
        data: const PendingTransactionData(title: 'Transaction details'),
        onClose: close,
        onRefresh: simulateAtlasRefresh,
        status: BullText(
          'Send',
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        amount: BullAmount.signedSats(
          125000,
          interactive: false,
          style: context.bullType.headline.copyWith(
            color: context.bull.secondary,
            fontWeight: FontWeight.w500,
          ),
        ),
        details: const BullDetailsTable(
          items: [
            BullDetailsTableItem(
              label: 'From wallet',
              displayValue: 'Secure Bitcoin',
            ),
            BullDetailsTableItem(
              label: 'Amount sent',
              displayValue: '125 000 sats',
            ),
            BullDetailsTableItem(
              label: 'Transaction fee',
              displayValue: '482 sats',
            ),
            BullDetailsTableItem(label: 'Status', displayValue: _status),
          ],
        ),
      );
}
