import '../generated/l10n/receive_localizations.dart' show ReceiveLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

enum ReceiveFeeWarningKind { highTotalFee, highProviderFee }

typedef ReceiveFeeWarning = ({ReceiveFeeWarningKind kind, double percent});

/// Raw values: the page formats the fiat equivalent itself. Without a price
/// [fiat] is null and no equivalent is shown.
typedef ReceiveAmountData = ({int sats, double? fiat, String fiatCurrencyCode});

/// The resolved invoice summary; pending fee and net values show placeholders.
class ReceiveInvoiceData {
  const ReceiveInvoiceData({
    required this.amount,
    required this.fees,
    required this.net,
    required this.note,
  });

  final ReceiveAmountData amount;
  final ReceiveAmountData? fees;
  final ReceiveAmountData? net;
  final String note;
}

/// The QR step of the receive flow (prototype `r-btc`, `r-liquid`, `r-ln`).
/// Payload construction, routing, clipboard operations and feature-owned
/// viewers remain with the caller.
///
/// Bitcoin and Liquid show the QR, the address as a link and a "More options"
/// section with the optional amount and the advanced settings; the address
/// opens with its Copy action, or copies on a long press. Lightning shows the
/// QR, the requested amount, its fees and what arrives, and copies the
/// invoice.
class ReceiveQrPage extends StatefulWidget {
  const ReceiveQrPage({
    super.key,
    required this.isLightning,
    required this.qrPayload,
    required this.addressText,
    required this.address,
    required this.onOpenAddress,
    required this.onCopyAddress,
    this.orderReview,
    this.amountInput,
    this.invoice,
    this.onEditAmount,
    this.onShowFees,
    this.disclosure,
    this.advancedSettings,
    this.warningId,
    this.warnings = const [],
    this.addressFailure,
    this.onRetry,
    this.optionsInitiallyExpanded = false,
    this.qrLogo,
    this.walletPicker,
  });

  final bool isLightning;
  final String qrPayload;
  final String addressText;

  /// Kept for callers that still build a viewer; the redesigned page draws
  /// the address itself.
  final Widget address;

  /// Opens the full address or invoice viewer (long press on the card).
  final VoidCallback onOpenAddress;

  /// Copies the bare address, or the invoice on Lightning.
  final VoidCallback onCopyAddress;
  final Widget? orderReview;
  final Widget? amountInput;
  final ReceiveInvoiceData? invoice;
  final VoidCallback? onEditAmount;
  final VoidCallback? onShowFees;
  final Widget? disclosure;
  final Widget? advancedSettings;
  final String? warningId;
  final List<ReceiveFeeWarning> warnings;
  final String? addressFailure;
  final VoidCallback? onRetry;

  /// Opens the options at first, for example when an amount is already set.
  final bool optionsInitiallyExpanded;

  /// The mark at the centre of the QR (the Bull logo).
  final Widget? qrLogo;

  /// Which wallet receives, above the QR when there is a choice (prototype
  /// `r-btc-multi`).
  final Widget? walletPicker;

  @override
  State<ReceiveQrPage> createState() => _ReceiveQrPageState();
}

class _ReceiveQrPageState extends State<ReceiveQrPage> {
  String? _acceptedSwapId;
  late bool _optionsOpen = widget.optionsInitiallyExpanded;

  bool get _warningShown {
    final warningId = widget.warningId;
    return warningId != null &&
        widget.warnings.isNotEmpty &&
        warningId != _acceptedSwapId;
  }

  bool get _ready =>
      widget.addressFailure == null &&
      widget.addressText.isNotEmpty &&
      !_warningShown;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.page,
            BullSpacing.lg,
            BullSpacing.page,
            BullSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?widget.orderReview,
              _qrDetails(context),
              if (!_warningShown) ...[
                if (widget.invoice case final invoice?)
                  _invoiceDetails(context, invoice)
                else
                  _options(context),
              ],
            ],
          ),
        ),
      ),
      ?_footer(context),
    ],
  );

  Widget? _footer(BuildContext context) {
    if (!widget.isLightning || _warningShown) return null;
    final loc = ReceiveLocalizations.of(context);
    final copy = BullButton.ink(
      label: loc.receiveCopyInvoice,
      iconData: BullIcons.contentCopy,
      iconFirst: true,
      uppercase: true,
      onPressed: _ready ? widget.onCopyAddress : null,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          BullSpacing.page,
          BullSpacing.xs,
          BullSpacing.page,
          BullSpacing.md,
        ),
        child: copy,
      ),
    );
  }

  Widget _warnings(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        for (final warning in widget.warnings)
          // Prototype `.note`: a red start bar, no icon, no fill.
          BullNotice(
            title: switch (warning.kind) {
              ReceiveFeeWarningKind.highTotalFee => loc.receiveHighFeeWarning,
              ReceiveFeeWarningKind.highProviderFee =>
                loc.receiveHighProviderFeeWarning,
            },
            body: switch (warning.kind) {
              ReceiveFeeWarningKind.highTotalFee =>
                loc.receiveHighFeeWarningDescription(
                  warning.percent.toStringAsFixed(2),
                ),
              ReceiveFeeWarningKind.highProviderFee =>
                loc.receiveHighProviderFeeWarningDescription(
                  warning.percent.toStringAsFixed(2),
                ),
            },
            tone: BullNoticeTone.error,
          ),
      ],
    );
  }

  Widget _qrDetails(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    final warningId = widget.warningId;
    final warned = warningId != null && widget.warnings.isNotEmpty;
    if (_warningShown) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _warnings(context),
          BullButton.ink(
            label: loc.receiveShowInvoiceAnyway,
            uppercase: true,
            onPressed: () => setState(() => _acceptedSwapId = warningId),
          ),
        ],
      );
    }
    if (widget.addressFailure case final failure?) {
      return Column(
        spacing: BullSpacing.sm,
        children: [
          Text(
            failure,
            textAlign: TextAlign.center,
            style: context.bullType.body.copyWith(
              fontWeight: FontWeight.w500,
              color: context.bull.error,
            ),
          ),
          if (widget.onRetry case final onRetry?)
            BullButton.secondary(
              label: loc.retry,
              uppercase: true,
              onPressed: onRetry,
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (warned) ...[_warnings(context), const Gap(16)],
        if (widget.walletPicker case final picker?) ...[
          picker,
          const Gap(BullSpacing.md),
        ],
        // The QR spans the content width, edge to edge with the rows below.
        LayoutBuilder(
          builder: (context, constraints) {
            final qrSize = constraints.maxWidth;
            return Semantics(
              container: true,
              image: true,
              label: loc.receiveQrCode,
              excludeSemantics: true,
              child: widget.qrPayload.isEmpty
                  ? BullShimmerBox(width: qrSize, height: qrSize)
                  : _QrCard(
                      data: widget.qrPayload,
                      size: qrSize,
                      logo: widget.qrLogo,
                    ),
            );
          },
        ),
        if (!widget.isLightning) ...[
          const Gap(BullSpacing.md),
          if (widget.addressText.isEmpty)
            const BullShimmerBox(width: double.infinity, height: 64)
          else
            // As in details: a tap opens the full address and its actions, a
            // long press copies what the QR holds.
            BullTextLink(
              oneLine: true,
              textAlign: TextAlign.center,
              text: widget.addressText,
              semanticsLabel: '${loc.receiveAddress}: ${widget.addressText}',
              onTap: widget.onOpenAddress,
              onLongPress: widget.onCopyAddress,
              onLongPressHint: loc.copyDialogButton,
            ),
          if (widget.disclosure case final disclosure?) ...[
            const Gap(BullSpacing.xs),
            Center(child: disclosure),
          ],
        ],
      ],
    );
  }

  /// Bitcoin and Liquid: the optional amount and the advanced settings,
  /// folded under "More options" unless something is already set.
  Widget _options(BuildContext context) {
    final input = widget.amountInput;
    final settings = widget.advancedSettings;
    if (input == null && settings == null) return const SizedBox.shrink();
    final loc = ReceiveLocalizations.of(context);
    final open = widget.isLightning || _optionsOpen;
    return Padding(
      padding: const EdgeInsets.only(top: BullSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (open) ...[
            if (input != null) ...[const Gap(BullSpacing.xs), input],
            ?settings,
          ],
          if (!widget.isLightning)
            BullMoreOptionsLink(
              label: _optionsOpen
                  ? loc.receiveFewerOptions
                  : loc.receiveMoreOptions,
              expanded: _optionsOpen,
              onPressed: () => setState(() => _optionsOpen = !_optionsOpen),
            ),
        ],
      ),
    );
  }

  Widget _invoiceDetails(BuildContext context, ReceiveInvoiceData invoice) {
    final loc = ReceiveLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Gap(BullSpacing.sm),
        _RequestedAmount(
          amount: invoice.amount,
          editLabel: loc.receiveEditAmount,
          editShortLabel: loc.receiveEdit,
          onEdit: widget.onEditAmount,
        ),
        const Gap(BullSpacing.xxs),
        Semantics(
          button: true,
          label: loc.receiveFeeDetails,
          child: BullSummaryRow(
            label: loc.receiveFees,
            onTap: widget.onShowFees,
            value: switch (invoice.fees) {
              final fees? => _ReceiveAmountValue(fees),
              null => const BullShimmerLine(width: 90, height: 16),
            },
          ),
        ),
        if (invoice.note.isNotEmpty)
          BullSummaryRow.text(label: loc.receiveMessage, value: invoice.note),
        BullSummaryRow(
          label: loc.receiveYouReceive,
          total: true,
          value: switch (invoice.net) {
            final net? => _ReceiveAmountValue(net),
            null => const BullShimmerLine(width: 90, height: 16),
          },
        ),
        if (widget.disclosure case final disclosure?) ...[
          const Gap(BullSpacing.xxs),
          Align(alignment: AlignmentDirectional.centerStart, child: disclosure),
        ],
      ],
    );
  }
}

/// The QR on its white card with a hairline (prototype `.qr`).
class _QrCard extends StatelessWidget {
  const _QrCard({required this.data, required this.size, this.logo});

  final String data;
  final double size;
  final Widget? logo;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: BullQrCode.cardColor(context),
      borderRadius: BorderRadius.circular(context.bullShapes.card),
      border: Border.all(color: context.bull.outline),
    ),
    // The white card is the quiet zone: the code keeps only two modules.
    child: BullQrCode(
      data: data,
      size: size - 2,
      quietZone: 2,
      logo: logo,
      backgroundColor: BullQrCode.cardColor(context),
      fill: true,
    ),
  );
}

/// The amount the invoice asks for, with its Edit action (prototype
/// `.reqamt.set`).
class _RequestedAmount extends StatelessWidget {
  const _RequestedAmount({
    required this.amount,
    required this.editLabel,
    required this.onEdit,
    this.editShortLabel,
  });

  final ReceiveAmountData amount;
  final String editLabel;
  final String? editShortLabel;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.input);
    return Material(
      color: colors.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.outline, width: 1.5),
      ),
      child: InkWell(
        borderRadius: radius,
        // The named Edit action below carries this for assistive technology;
        // the whole card is only a larger pointer target.
        excludeFromSemantics: true,
        onTap: onEdit,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
          child: Row(
            children: [
              BullIcon(BullIcons.edit, size: 18, color: colors.text),
              const Gap(10),
              Expanded(
                child: BullAmount.signedSats(
                  amount.sats,
                  interactive: false,
                  style: context.bullType.subtitle.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Semantics(
                container: true,
                button: true,
                label: editLabel,
                onTap: onEdit,
                excludeSemantics: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: Center(
                    child: Text(
                      (editShortLabel ?? editLabel).toUpperCase(),
                      style: context.bullType.sectionLabel.copyWith(
                        color: colors.primaryText,
                        decoration: TextDecoration.underline,
                        decorationColor: colors.primaryText,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum ReceiveFeeKind { transfer, sendNetwork, network, serverNetwork }

typedef ReceiveFeeItem = ({ReceiveFeeKind kind, ReceiveAmountData amount});

enum ReceiveFeeReferenceKind { swapId, transfer }

/// The fee breakdown sheet (prototype `r-ln-fees`). It can be rebuilt with
/// new amounts while open.
class ReceiveFeesSection extends StatelessWidget {
  static Future<void> show(BuildContext context, {required Widget child}) =>
      BullBottomSheet.show<void>(context: context, child: child);

  const ReceiveFeesSection({
    super.key,
    required this.onClose,
    required this.pending,
    required this.fees,
    required this.referenceKind,
    required this.reference,
    required this.onCopyReference,
    this.total,
    this.transferFeePercent,
  });

  final VoidCallback onClose;
  final bool pending;
  final List<ReceiveFeeItem> fees;

  /// The swap provider's rate in percent units (0.25 is 0.25%), named on the
  /// transfer fee line. Null when the swap carries no rate.
  final double? transferFeePercent;

  /// The sum, closing the list with an ink rule.
  final ReceiveAmountData? total;
  final ReceiveFeeReferenceKind referenceKind;
  final String? reference;
  final VoidCallback? onCopyReference;

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    final total = this.total;
    final reference = this.reference;
    final transferFeeRate = FormatAmount.percent(
      transferFeePercent,
      locale: bullDateLocale(context),
    );
    final referenceLabel = switch (referenceKind) {
      ReceiveFeeReferenceKind.swapId => loc.receiveSwapId,
      ReceiveFeeReferenceKind.transfer => loc.swapTransferTitle,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.xs,
        BullSpacing.page,
        BullSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              loc.receiveFeeDetails,
              style: context.bullType.sheetTitle,
            ),
          ),
          const Gap(BullSpacing.sm),
          if (pending) const BullShimmerLine(width: 90, height: 16),
          for (final fee in fees)
            BullSummaryRow(
              label: switch (fee.kind) {
                ReceiveFeeKind.transfer => switch (transferFeeRate) {
                  final rate? => loc.receiveTransferFeeWithRate(rate),
                  null => loc.receiveTransferFee,
                },
                ReceiveFeeKind.sendNetwork => loc.receiveSendNetworkFee,
                ReceiveFeeKind.network => loc.receiveNetworkFee,
                ReceiveFeeKind.serverNetwork => loc.receiveServerNetworkFees,
              },
              value: _ReceiveAmountValue(fee.amount),
            ),
          if (total != null)
            BullSummaryRow(
              label: loc.receiveTotalFee,
              total: true,
              value: _ReceiveAmountValue(total),
            ),
          if (reference != null && reference.isNotEmpty)
            Semantics(
              button: true,
              label: '${loc.copyDialogButton} $referenceLabel',
              value: reference,
              excludeSemantics: true,
              onTap: onCopyReference,
              child: InkWell(
                onTap: onCopyReference,
                child: BullSummaryRow(
                  label: referenceLabel,
                  divider: false,
                  value: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          reference,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: BullAddressGrid.style(context, compact: true),
                        ),
                      ),
                      const Gap(6),
                      const BullIcon(BullIcons.contentCopy, size: 14),
                    ],
                  ),
                ),
              ),
            ),
          const Gap(BullSpacing.sm),
          Text(
            loc.receiveFeeExplanation,
            textAlign: TextAlign.start,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          const Gap(BullSpacing.md),
          BullButton.secondary(
            label: loc.closeDialogButton,
            uppercase: true,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _ReceiveAmountValue extends StatelessWidget {
  const _ReceiveAmountValue(this.amount);

  final ReceiveAmountData amount;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min,
    children: [
      BullAmount.signedSats(
        amount.sats,
        textAlign: TextAlign.end,
        interactive: false,
      ),
      BullFiatEquivalent(switch (amount.fiat) {
        final value? => FormatAmount.fiat(value, amount.fiatCurrencyCode),
        null => null,
      }),
    ],
  );
}
