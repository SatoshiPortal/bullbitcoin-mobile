import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        DefaultTextStyle,
        EdgeInsetsDirectional,
        FocusScope,
        WrapAlignment,
        WrapCrossAlignment;
import 'package:primitives/primitives.dart' show BitcoinUnit;

Widget sendRecipientSummary({
  required Widget address,
  required String editLabel,
  required VoidCallback? onEdit,
}) => BullBorderedTile(
  onTap: null,
  padding: const EdgeInsetsDirectional.only(
    start: BullSpacing.md,
    top: BullSpacing.xs,
    end: BullSpacing.xs,
    bottom: BullSpacing.xs,
  ),
  child: Row(
    children: [
      Expanded(child: address),
      const Gap(BullSpacing.sm),
      BullFieldAction(
        icon: BullIcons.edit,
        label: editLabel,
        onPressed: onEdit,
      ),
    ],
  ),
);

Widget sendAmountField({
  required BitcoinUnit canonicalUnit,
  required TextEditingController amountController,
  required BitcoinUnit bitcoinDisplayUnit,
  required ValueChanged<BitcoinUnit> onBitcoinUnitChanged,
  required String? defaultCurrencyCode,
  required List<BullAmountCurrency> currencies,
  required bool isLiquid,
  required String? error,
  bool readOnly = false,
  FocusNode? focusNode,
  ValueChanged<BullAmountInputValue>? onEntryChanged,
  bool isMax = false,
  bool maxLoading = false,
  BigInt? maxAmountSat,
}) => BullAmountInput(
  // Prototype `s-amount`: the amount is the page's hero.
  hero: true,
  canonicalUnit: canonicalUnit,
  amountController: amountController,
  bitcoinDisplayUnit: bitcoinDisplayUnit,
  onBitcoinUnitChanged: onBitcoinUnitChanged,
  defaultCurrencyCode: defaultCurrencyCode,
  currencies: currencies,
  isLiquid: isLiquid,
  error: error,
  readOnly: readOnly,
  focusNode: focusNode,
  onEntryChanged: onEntryChanged,
  isMax: isMax,
  maxLoading: maxLoading,
  maxAmountSat: maxAmountSat,
);

Widget sendFixedAmountField(
  BuildContext context,
  Widget field,
  String message,
) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    field,
    const Gap(BullSpacing.xs),
    // Prototype `s-amount-locked`: a lock beside the reason.
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        BullIcon(BullIcons.lock, size: 14, color: context.bull.textMuted),
        const Gap(BullSpacing.xxs),
        Flexible(
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: context.bullType.label.copyWith(
              color: context.bull.textMuted,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    ),
  ],
);

Widget sendBalanceLine(BuildContext context, String label, Widget balance) =>
    Wrap(
      spacing: BullSpacing.xxs,
      children: [
        Text(
          label,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
        balance,
      ],
    );

Widget sendBalanceValue(String text, TextStyle style, VoidCallback onTap) =>
    Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Text(
          text,
          textAlign: TextAlign.end,
          style: style.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );

/// The From row (prototype `s-amount`): a caption above the wallet, each
/// wallet marked with its coin.
Widget sendWalletPicker(
  BuildContext context, {
  required String caption,
  required String? value,
  required List<({String id, String label, bool liquid})> wallets,
  required ValueChanged<String>? onChanged,
}) => BullDropdown<String>(
  caption: caption,
  value: value,
  items: [
    for (final wallet in wallets)
      BullPickerItem(
        value: wallet.id,
        label: wallet.label,
        leading: BullIcon(
          wallet.liquid ? BullIcons.waterDrop : BullIcons.currencyBitcoin,
          size: 22,
          color: wallet.liquid
              ? context.bull.liquidTeal
              : context.bull.bitcoinOrange,
        ),
      ),
  ],
  onChanged: onChanged,
);

/// Recipient and amount share a page; the screen owner supplies verified views
/// and callbacks without exposing wallet entities to the layout.
class SendPaymentPage extends StatelessWidget {
  const SendPaymentPage({
    super.key,
    required this.title,
    required this.recipientLabel,
    required this.recipient,
    required this.amountLabel,
    required this.amount,
    required this.balance,
    required this.fromLabel,
    required this.wallet,
    required this.maxLabel,
    required this.settingsLabel,
    required this.continueLabel,
    required this.onBack,
    required this.onSettings,
    required this.onMax,
    required this.onContinue,
    this.recipientReady = false,
    this.isBusy = false,
    this.showMax = true,
    this.showSettings = true,
    this.extra,
    this.settingsSummary,
    this.myWalletLabel,
    this.onMyWallet,
    this.recipientSummary,
  });

  final String title;
  final String recipientLabel;
  final Widget recipient;
  final String amountLabel;
  final Widget amount;
  final Widget balance;
  final String fromLabel;

  /// The source wallet picker, shown under the recipient once it is valid.
  final Widget wallet;
  final String maxLabel;
  final String settingsLabel;
  final String continueLabel;
  final VoidCallback onBack;
  final VoidCallback onSettings;
  final VoidCallback? onMax;
  final VoidCallback? onContinue;
  final bool recipientReady;
  final bool isBusy;
  final bool showMax;
  final bool showSettings;
  final Widget? extra;

  /// What Advanced settings hold, under its row (prototype `s-manual`).
  final String? settingsSummary;

  /// "Send to one of my wallets", on the recipient step only.
  final String? myWalletLabel;
  final VoidCallback? onMyWallet;

  /// "To bcrt1qaq…ccyl" at the top of the amount step (prototype `s-amount`),
  /// in place of the recipient field.
  final Widget? recipientSummary;

  Widget _section(BuildContext context, String label) => Padding(
    padding: const EdgeInsets.only(bottom: BullSpacing.xs),
    child: Semantics(
      header: true,
      child: Text(
        label.toUpperCase(),
        style: context.bullType.sectionLabel.copyWith(
          color: context.bull.textMuted,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => BullScaffold(
    backgroundColor: context.bull.background,
    resizeToAvoidBottomInset: true,
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullTopBar(title: title, onBack: onBack),
          Expanded(
            // Tapping outside a field closes the keyboard: the iOS number pad
            // has no key to do it.
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusScope.of(context).unfocus(),
              child: recipientReady
                  ? _amountStep(context)
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        BullSpacing.page,
                        BullSpacing.xs,
                        BullSpacing.page,
                        BullSpacing.md,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _section(context, recipientLabel),
                          recipient,
                          if ((myWalletLabel, onMyWallet) case (
                            final label?,
                            final open?,
                          )) ...[
                            const Gap(BullSpacing.sm),
                            BullListRow(
                              title: label,
                              icon: BullIcons.accountBalanceWallet,
                              density: BullListRowDensity.compact,
                              enabled: !isBusy,
                              onTap: open,
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              0,
              BullSpacing.page,
              BullSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Advanced settings belong to the recipient step (prototype
                // `s-manual`); the amount step ends on From and Next.
                if (showSettings &&
                    !recipientReady &&
                    MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                  // The shared entry, as on every other Advanced settings.
                  BullSettingsEntryTile(
                    label: settingsLabel,
                    summary: settingsSummary,
                    onPressed: onSettings,
                  ),
                  const Gap(BullSpacing.xs),
                ],
                BullButton.primary(
                  label: continueLabel,
                  uppercase: true,
                  onPressed: isBusy ? null : onContinue,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

extension on SendPaymentPage {
  /// Prototype `s-amount`: the recipient on top, the amount in the middle of
  /// the screen, the paying wallet at the bottom.
  Widget _amountStep(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final summary = recipientSummary;
    const padding = EdgeInsets.fromLTRB(
      BullSpacing.page,
      BullSpacing.xs,
      BullSpacing.page,
      BullSpacing.xs,
    );
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        reverse: keyboard,
        padding: padding,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.maxHeight.isFinite
                ? constraints.maxHeight - padding.vertical
                : 0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (summary != null)
                DefaultTextStyle.merge(
                  textAlign: TextAlign.center,
                  style: context.bullType.caption.copyWith(
                    color: context.bull.textMuted,
                  ),
                  child: summary,
                )
              else
                recipient,
              Padding(
                padding: const EdgeInsets.symmetric(vertical: BullSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Prototype `.amt`: the amount is the screen.
                    Semantics(
                      label: amountLabel,
                      container: true,
                      child: amount,
                    ),
                    const Gap(BullSpacing.xs),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DefaultTextStyle.merge(
                          style: context.bullType.caption.copyWith(
                            color: context.bull.textMuted,
                          ),
                          child: balance,
                        ),
                        if (showMax) ...[
                          Text(
                            ' · ',
                            style: context.bullType.caption.copyWith(
                              color: context.bull.textMuted,
                            ),
                          ),
                          BullInlineTextButton(
                            onPressed: onMax,
                            child: Text(
                              maxLabel,
                              style: context.bullType.caption.copyWith(
                                fontWeight: FontWeight.w700,
                                color: onMax == null
                                    ? context.bull.textMuted
                                    : context.bull.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (extra case final widget?) ...[
                    widget,
                    const Gap(BullSpacing.md),
                  ],
                  wallet,
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
