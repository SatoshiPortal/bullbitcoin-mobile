import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Builder, MaterialLocalizations;

class ExchangeDashboardFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeDashboardFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      void exit() => AtlasLink.back(context, fallbackEntryId: 'home-wallet');
      final variant = AtlasFixtureVariants.of(context, entry.id);
      return ExchangeDashboardSurface(
        body: switch (variant) {
          'loading' => ExchangeDashboardStatus.loading(onExit: exit),
          'failure' => ExchangeDashboardStatus.failure(
            onExit: exit,
            message: 'Could not load the exchange account.',
            retryLabel: 'Retry',
            onRetry: () {},
          ),
          _ => _dashboard(context, exit, variant),
        },
      );
    },
  );
}

ExchangeDashboardPage _dashboard(
  BuildContext context,
  VoidCallback exit,
  String variant,
) => ExchangeDashboardPage(
  depositButton: 'Deposit',
  withdrawButton: 'Withdraw',
  settingsScreenTitle: 'Settings',

  top: ExchangeDashboardTop(
    balances: const ['250.00 CAD', '0.00125000 BTC'],
    showChart: false,
    actions: BullQuickActionBar(
      children: [
        BullQuickAction(
          label: 'Buy',
          icon: BullIcons.addCircleOutline,
          onPressed: () => AtlasLink.open(context, 'exchange-buy'),
        ),
        BullQuickAction(
          label: 'Sell',
          icon: BullIcons.sell,
          onPressed: () => AtlasLink.open(context, 'exchange-sell'),
        ),
        BullQuickAction(
          label: 'Pay',
          icon: BullIcons.receiptLong,
          onPressed: () => AtlasLink.open(context, 'exchange-pay'),
        ),
        BullQuickAction(
          label: 'More',
          icon: BullIcons.moreHoriz,
          outlined: true,
          onPressed: () {},
        ),
      ],
    ),
  ),
  cards: [
    if (variant == 'limited')
      ExchangeDashboardVerificationCard(
        title: 'Complete your KYC',
        subtitle: 'To remove transaction limits',
        levels: const ['Limited'],
        onTap: () => AtlasLink.open(context, 'exchange-kyc'),
      ),
    ExchangeDashboardToggleTile(
      label: 'Activate Recurring Buy',
      value: false,
      onChanged: (_) => AtlasLink.open(context, 'exchange-dca'),
    ),
    ExchangeDashboardToggleTile(
      label: 'Activate Auto-Buy',
      value: false,
      onChanged: (_) => AtlasLink.open(context, 'exchange-auto-buy'),
    ),
    ExchangeLimitOrdersCard.empty(
      title: 'Limit orders',
      onCreate: () => AtlasLink.open(context, 'exchange-limit-create'),
    ),
  ],
  announcements: variant == 'announcement' ? _announcement(context) : null,
  onRefresh: () async {},
  chartVisible: (_) => false,
  onHideChart: (_) {},
  onDeposit: () => AtlasLink.open(context, 'exchange-fund'),
  onWithdraw: () => AtlasLink.open(context, 'exchange-withdraw'),
  onExit: exit,
  onOpenSettings: () => AtlasLink.open(context, 'settings-hub'),
);

ExchangeDashboardAnnouncements _announcement(BuildContext context) {
  const title = 'Scheduled maintenance';
  const description =
      'Some exchange services will be briefly unavailable during maintenance.';
  return ExchangeDashboardAnnouncements(
    announcements: [
      (
        title: title,
        description: description,
        onTap: () => BullBottomSheet.show<void>(
          context: context,
          child: Builder(
            builder: (sheetContext) => ExchangeDashboardAnnouncementSheet(
              title: title,
              description: description,
              closeTooltip: MaterialLocalizations.of(sheetContext)
                  .closeButtonTooltip,
              onClose: () => Navigator.of(sheetContext).pop(),
            ),
          ),
        ),
      ),
    ],
  );
}
