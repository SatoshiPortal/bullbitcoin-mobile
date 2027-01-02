import 'dart:async' show unawaited;

import '../generated/l10n/send_localizations.dart' show SendLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        DecoratedBox,
        DefaultTextStyle,
        FocusScope,
        Scrollable,
        Tooltip,
        WrapAlignment,
        WrapCrossAlignment;
import 'package:primitives/primitives.dart'
    show BitcoinUnit, FormatAmount, Sats;

import 'send_payment_issue.dart';

typedef SendPaymentWalletChoice = ({String id, String label, bool liquid});

typedef SendPaymentBalanceChoice = ({String currencyCode, String label});

typedef SendPaymentAmountData = ({
  BitcoinUnit canonicalUnit,
  TextEditingController controller,
  String? currencyCode,
  List<BullAmountCurrency> currencies,
  bool isLiquid,
  bool fixedByRequest,
  SendPaymentIssue? issue,
  FocusNode? focusNode,
  ValueChanged<BullAmountInputValue>? onEntryChanged,
  bool isMax,
  bool maxLoading,
  BigInt? maxAmountSat,
});

/// The full recipient remains available to accessibility services.
Widget sendRecipientCaption(
  BuildContext context,
  String address, {
  bool invoice = false,
}) {
  final copy = SendLocalizations.of(context);
  final suffix = invoice ? copy.sendLightningInvoice : null;
  final short = address.length > 16
      ? '${address.substring(0, 8)}…${address.substring(address.length - 4)}'
      : address;
  const marker = '\u0000';
  final parts = copy.sendToRecipient(marker).split(marker);
  final muted = context.bullType.caption.copyWith(
    color: context.bull.textMuted,
  );
  return Semantics(
    label: [copy.sendToRecipient(address), ?suffix].join(' · '),
    excludeSemantics: true,
    child: Text.rich(
      TextSpan(
        style: muted,
        children: [
          TextSpan(text: parts.first),
          TextSpan(
            text: short,
            style: context.bullType.mono.copyWith(
              fontSize: muted.fontSize,
              color: context.bull.text,
            ),
          ),
          if (parts.length > 1) TextSpan(text: parts.sublist(1).join()),
          if (suffix != null) TextSpan(text: ' · $suffix'),
        ],
      ),
      textAlign: TextAlign.center,
    ),
  );
}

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
  String amountEquivalent = '',
}) => BullAmountInput(
  hero: true,
  canonicalUnit: canonicalUnit,
  amountController: amountController,
  bitcoinDisplayUnit: bitcoinDisplayUnit,
  onBitcoinUnitChanged: onBitcoinUnitChanged,
  defaultCurrencyCode: defaultCurrencyCode,
  currencies: currencies,
  isLiquid: isLiquid,
  error: error,
  amountEquivalent: amountEquivalent,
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

Widget sendBalanceValue(
  BuildContext context, {
  required String number,
  required String unit,
  required TextStyle style,
  required VoidCallback onTap,
}) => Semantics(
  button: true,
  child: GestureDetector(
    onTap: onTap,
    child: Text.rich(
      TextSpan(
        text: number,
        children: [
          TextSpan(
            text: ' $unit',
            style: TextStyle(color: context.bull.textMuted),
          ),
        ],
      ),
      textAlign: TextAlign.end,
      style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    ),
  ),
);

/// The From row (prototype `s-amount`): a caption above the wallet with its
/// network in text.
Widget sendWalletPicker(
  BuildContext context, {
  required String caption,
  required String? value,
  required List<SendPaymentWalletChoice> wallets,
  required ValueChanged<String>? onChanged,
  List<SendPaymentBalanceChoice> balances = const [],
  ValueChanged<String>? onBalanceChosen,
}) {
  final copy = SendLocalizations.of(context);
  String network({required bool liquid}) =>
      liquid ? copy.transactionNetworkLiquid : copy.transactionNetworkBitcoin;
  final selected = wallets.where((w) => w.id == value).firstOrNull;
  return BullDropdown<String>(
    caption: selected == null
        ? caption
        : '$caption · ${network(liquid: selected.liquid)}',
    value: value,
    items: [
      for (final wallet in wallets)
        BullPickerItem(
          value: wallet.id,
          label: wallet.label,
          subtitle: network(liquid: wallet.liquid),
        ),
      for (final balance in balances)
        BullPickerItem(
          value: balance.currencyCode,
          label: balance.label,
          subtitle: copy.sendBuyAndSend,
        ),
    ],
    onChanged: onChanged == null
        ? null
        : (chosen) => balances.any((balance) => balance.currencyCode == chosen)
              ? onBalanceChosen?.call(chosen)
              : onChanged(chosen),
  );
}

Widget _fixedSource(
  BuildContext context, {
  required String caption,
  required String label,
}) => DecoratedBox(
  decoration: BoxDecoration(
    border: Border(top: BorderSide(color: context.bull.outlineVariant)),
  ),
  child: ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 56),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            caption,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.bullType.body.copyWith(
              fontWeight: FontWeight.w600,
              color: context.bull.text,
            ),
          ),
        ],
      ),
    ),
  ),
);

/// Recipient and amount share a page; the screen owner supplies verified views
/// and callbacks without exposing wallet entities to the layout.
class SendPaymentPage extends StatelessWidget {
  const SendPaymentPage({
    super.key,
    required this.recipient,
    required this.amount,
    required this.balanceSat,
    required this.walletId,
    required this.wallets,
    required this.unit,
    required this.onUnitChanged,
    required this.onWalletChanged,
    required this.onBack,
    required this.onSettings,
    required this.onMax,
    required this.onContinue,
    required this.recipientReady,
    required this.isBusy,
    required this.showMax,
    required this.showSettings,
    this.onConsolidate,
    this.onMyWallet,
    this.recipientAddress,
    this.note,
    this.fixedSource,
    this.amountReadOnly = false,
    this.amountEquivalent = '',
    this.externalIssue,
    this.maxDisabledHint,
    this.balanceText,
    this.keepAmountVisibleWithKeyboard = false,
    this.balances = const [],
    this.onBalanceChosen,
  });

  final Widget recipient;
  final SendPaymentAmountData amount;
  final int? balanceSat;
  final String? walletId;
  final List<SendPaymentWalletChoice> wallets;
  final BitcoinUnit unit;
  final ValueChanged<BitcoinUnit> onUnitChanged;
  final ValueChanged<String>? onWalletChanged;

  /// Fiat balances that can pay instead, offered after the wallets. Choosing
  /// one leaves the page for its purchase, so none is ever the selected row.
  final List<SendPaymentBalanceChoice> balances;
  final ValueChanged<String>? onBalanceChosen;
  final VoidCallback onBack;
  final VoidCallback onSettings;
  final VoidCallback? onMax;
  final VoidCallback? onContinue;
  final bool recipientReady;
  final bool isBusy;
  final bool showMax;
  final bool showSettings;
  final VoidCallback? onConsolidate;
  final Widget? note;
  final ({String label, String network})? fixedSource;
  final bool amountReadOnly;
  final String amountEquivalent;
  final ({String message, bool concernsAmount})? externalIssue;
  final String? maxDisabledHint;

  /// A resolved balance value, for example a privacy mask.
  final String? balanceText;
  final bool keepAmountVisibleWithKeyboard;

  /// "Send to one of my wallets", on the recipient step only.
  final VoidCallback? onMyWallet;

  /// "To bcrt1qaq…ccyl" at the top of the amount step (prototype `s-amount`),
  /// in place of the recipient field.
  final String? recipientAddress;

  @override
  Widget build(BuildContext context) {
    final copy = SendLocalizations.of(context);
    return BullScaffold(
      backgroundColor: context.bull.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: copy.sendTitle, onBack: onBack),
            Expanded(
              // Tapping outside a field closes the keyboard: the iOS number pad
              // has no key to do it.
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => FocusScope.of(context).unfocus(),
                child: recipientReady
                    ? _amountStep(context, copy)
                    : _recipientStep(context, copy),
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
                      label: copy.sendAdvancedSettings,
                      summary: copy.sendAdvancedSettingsSummary,
                      onPressed: onSettings,
                    ),
                    const Gap(BullSpacing.xs),
                  ],
                  BullButton.primary(
                    label: recipientReady ? copy.sendNext : copy.sendContinue,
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
}

extension on SendPaymentPage {
  Widget _maxControl(BuildContext context, SendLocalizations copy) {
    final control = BullInlineTextButton(
      onPressed: onMax,
      child: Text(
        copy.swapMax,
        style: context.bullType.caption.copyWith(
          fontWeight: FontWeight.w700,
          color: onMax == null ? context.bull.textMuted : context.bull.primary,
        ),
      ),
    );
    final hint = maxDisabledHint;
    if (onMax != null || hint == null) return control;
    return Semantics(
      button: true,
      enabled: false,
      label: copy.swapMax,
      hint: hint,
      excludeSemantics: true,
      child: Tooltip(message: hint, excludeFromSemantics: true, child: control),
    );
  }

  Widget _recipientStep(BuildContext context, SendLocalizations copy) {
    // Anchor on BullSizes.input (boxed input minimum height); a taller box grows downwards.
    return LayoutBuilder(
      builder: (context, constraints) {
        final topOffset = constraints.maxHeight.isFinite
            ? ((constraints.maxHeight - BullSizes.input) / 2).clamp(
                BullSpacing.xs,
                double.infinity,
              )
            : BullSpacing.xs;
        final padding = EdgeInsets.fromLTRB(
          BullSpacing.page,
          topOffset,
          BullSpacing.page,
          BullSpacing.md,
        );
        final minHeight = constraints.maxHeight.isFinite
            ? (constraints.maxHeight - padding.vertical).clamp(
                0.0,
                double.infinity,
              )
            : 0.0;
        return SingleChildScrollView(
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                recipient,
                if (onMyWallet case final open?) ...[
                  const Gap(BullSpacing.sm),
                  BullListRow(
                    title: copy.sendToOneOfMyWallets,
                    icon: BullIcons.accountBalanceWallet,
                    density: BullListRowDensity.compact,
                    enabled: !isBusy,
                    onTap: open,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  /// Prototype `s-amount`: the recipient on top, the amount in the middle of
  /// the screen, the paying wallet at the bottom.
  Widget _amountStep(BuildContext context, SendLocalizations copy) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final summary = recipientAddress;
    final field = sendAmountField(
      canonicalUnit: amount.canonicalUnit,
      amountController: amount.controller,
      bitcoinDisplayUnit: unit,
      onBitcoinUnitChanged: onUnitChanged,
      defaultCurrencyCode: amount.currencyCode,
      currencies: amount.currencies,
      isLiquid: amount.isLiquid,
      error: switch (externalIssue) {
        (message: final message, concernsAmount: true) => message,
        _ => amount.issue?.localized(copy),
      },
      readOnly: amount.fixedByRequest || amountReadOnly,
      amountEquivalent: amountEquivalent,
      focusNode: amount.focusNode,
      onEntryChanged: amount.onEntryChanged,
      isMax: amount.isMax,
      maxLoading: amount.maxLoading,
      maxAmountSat: amount.maxAmountSat,
    );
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
                  child: sendRecipientCaption(context, summary),
                )
              else
                recipient,
              Padding(
                padding: const EdgeInsets.symmetric(vertical: BullSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Prototype `.amt`: the amount is the screen.
                    _AmountEditorVisibility(
                      active: keyboard && keepAmountVisibleWithKeyboard,
                      child: Semantics(
                        label: copy.sendAmount,
                        container: true,
                        child: amount.fixedByRequest
                            ? sendFixedAmountField(
                                context,
                                field,
                                copy.sendAmountSetByRequest,
                              )
                            : field,
                      ),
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
                          child: Text(switch ((balanceText, balanceSat)) {
                            (final text?, _) => copy.sendAvailableAmount(text),
                            (_, final sats?) => copy.sendAvailableAmount(
                              unit == BitcoinUnit.sats
                                  ? FormatAmount.sats(sats)
                                  : '${Sats.fromInt(sats).toBitcoinText(unit)} ${unit.code}',
                            ),
                            _ => '',
                          }),
                        ),
                        if (showMax) ...[
                          Text(
                            ' · ',
                            style: context.bullType.caption.copyWith(
                              color: context.bull.textMuted,
                            ),
                          ),
                          _maxControl(context, copy),
                        ],
                      ],
                    ),
                    if (externalIssue case (
                      message: final message,
                      concernsAmount: false,
                    )) ...[
                      const Gap(BullSpacing.md),
                      Semantics(
                        liveRegion: true,
                        child: BullNotice(
                          body: message,
                          tone: BullNoticeTone.error,
                        ),
                      ),
                    ],
                    if (note case final field?) ...[
                      const Gap(BullSpacing.md),
                      field,
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (onConsolidate case final consolidate?) ...[
                    BullNotice(
                      body: copy.consolidationRequiredTitle,
                      tone: BullNoticeTone.warning,
                      onTap: consolidate,
                    ),
                    const Gap(BullSpacing.md),
                  ],
                  if (fixedSource case (
                    label: final label,
                    network: final network,
                  ))
                    _fixedSource(
                      context,
                      caption: '${copy.sendFrom} · $network',
                      label: label,
                    )
                  else
                    sendWalletPicker(
                      context,
                      caption: copy.sendFrom,
                      value: walletId,
                      wallets: wallets,
                      balances: balances,
                      onChanged: onWalletChanged,
                      onBalanceChosen: onBalanceChosen,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _AmountEditorVisibility extends StatelessWidget {
  const _AmountEditorVisibility({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        unawaited(Scrollable.ensureVisible(context, alignment: 0.5));
      });
    }
    return child;
  }
}
