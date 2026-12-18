import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ReceiveFeeWarningData = ({String title, String description});
typedef ReceiveAmountData = ({int sats, String? fiat});

/// The resolved invoice summary; pending fee and net values show placeholders.
class ReceiveInvoiceData {
  const ReceiveInvoiceData({
    required this.amount,
    required this.amountLabel,
    required this.fees,
    required this.feesLabel,
    required this.net,
    required this.netLabel,
    required this.editLabel,
    required this.feeDetailsLabel,
    required this.noteLabel,
    required this.note,
    this.editShortLabel,
  });

  final ReceiveAmountData amount;
  final String amountLabel;
  final ReceiveAmountData? fees;
  final String feesLabel;
  final ReceiveAmountData? net;
  final String netLabel;
  final String editLabel;
  final String feeDetailsLabel;
  final String noteLabel;
  final String note;

  /// The visible word on the amount's action (Edit); [editLabel] still names
  /// it for assistive technology.
  final String? editShortLabel;
}

/// The QR step of the receive flow (prototype `r-btc`, `r-liquid`, `r-ln`).
/// Payload construction, routing, clipboard operations and feature-owned
/// viewers remain with the caller.
///
/// Bitcoin and Liquid show the QR, the address in groups of four and a
/// "More options" section with the optional amount and the advanced settings;
/// the foot copies the payment link or the bare address. Lightning shows the
/// QR, the requested amount, its fees and what arrives, and copies the
/// invoice.
class ReceiveQrPage extends StatefulWidget {
  const ReceiveQrPage({
    super.key,
    required this.isLightning,
    required this.qrPayload,
    required this.qrLabel,
    required this.addressLabel,
    required this.addressText,
    required this.copyAddressLabel,
    required this.address,
    required this.onOpenAddress,
    required this.onCopyAddress,
    this.orderReview,
    this.amountLabel,
    this.amountInput,
    this.invoice,
    this.onEditAmount,
    this.onShowFees,
    this.disclosure,
    this.advancedSettings,
    this.warningId,
    this.warnings = const [],
    this.showInvoiceAnywayLabel,
    this.addressFailure,
    this.retryLabel,
    this.onRetry,
    this.copyAddressButtonLabel,
    this.openAddressLabel,
    this.moreOptionsLabel,
    this.fewerOptionsLabel,
    this.optionsInitiallyExpanded = false,
    this.qrLogo,
    this.walletPicker,
  });

  final bool isLightning;
  final String qrPayload;

  /// Names the QR for assistive technology; the QR itself takes no tap.
  final String qrLabel;
  final String addressLabel;
  final String addressText;

  /// Semantic name of the copy action on the address card.
  final String copyAddressLabel;

  /// Kept for callers that still build a viewer; the redesigned page draws
  /// the address itself.
  final Widget address;

  /// Opens the full address or invoice viewer (long press on the card).
  final VoidCallback onOpenAddress;

  /// Copies the bare address, or the invoice on Lightning.
  final VoidCallback onCopyAddress;
  final Widget? orderReview;
  final String? amountLabel;
  final Widget? amountInput;
  final ReceiveInvoiceData? invoice;
  final VoidCallback? onEditAmount;
  final VoidCallback? onShowFees;
  final Widget? disclosure;
  final Widget? advancedSettings;
  final String? warningId;
  final List<ReceiveFeeWarningData> warnings;
  final String? showInvoiceAnywayLabel;
  final String? addressFailure;
  final String? retryLabel;
  final VoidCallback? onRetry;

  /// Label of the main footer action: Copy address, or Copy invoice.
  final String? copyAddressButtonLabel;

  /// When set, a tap on the address opens [onOpenAddress] (its copy, link,
  /// explorer and share actions) instead of copying, and names that tap.
  final String? openAddressLabel;

  /// Label of the in-place disclosure for the amount and advanced settings.
  final String? moreOptionsLabel;

  /// Its label once open (prototype "Fewer options"); the closed label
  /// otherwise.
  final String? fewerOptionsLabel;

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
    final copyLabel = widget.copyAddressButtonLabel;
    if (copyLabel == null || _warningShown) return null;
    final copy = BullButton.ink(
      label: copyLabel,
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

  Widget _warnings(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      for (final warning in widget.warnings)
        // Prototype `.note`: a red start bar, no icon, no fill.
        BullNotice(
          title: warning.title,
          body: warning.description,
          tone: BullNoticeTone.error,
        ),
    ],
  );

  Widget _qrDetails(BuildContext context) {
    final warningId = widget.warningId;
    final warned = warningId != null && widget.warnings.isNotEmpty;
    if (_warningShown) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _warnings(context),
          if (widget.showInvoiceAnywayLabel case final label?)
            BullButton.ink(
              label: label,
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
          if (widget.retryLabel case final label?)
            BullButton.secondary(
              label: label,
              uppercase: true,
              onPressed: widget.onRetry,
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
              label: widget.qrLabel,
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
            BullAddressCard(
              address: widget.addressText,
              label: widget.addressLabel,
              copyLabel: widget.copyAddressLabel,
              onCopy: widget.onCopyAddress,
              onLongPress: widget.onOpenAddress,
              // A tap opens the address sheet, as in details; a long press
              // copies.
              onOpen: widget.openAddressLabel == null
                  ? null
                  : widget.onOpenAddress,
              openLabel: widget.openAddressLabel,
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
    final moreLabel = widget.moreOptionsLabel;
    final open = moreLabel == null || _optionsOpen;
    return Padding(
      padding: const EdgeInsets.only(top: BullSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (open) ...[
            if (input != null) ...[
              const Gap(BullSpacing.xs),
              if (widget.amountLabel case final label?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    label.toUpperCase(),
                    style: context.bullType.sectionLabel.copyWith(
                      color: context.bull.textMuted,
                    ),
                  ),
                ),
              input,
            ],
            ?settings,
          ],
          if (moreLabel != null)
            BullMoreOptionsLink(
              label: _optionsOpen
                  ? widget.fewerOptionsLabel ?? moreLabel
                  : moreLabel,
              expanded: _optionsOpen,
              onPressed: () => setState(() => _optionsOpen = !_optionsOpen),
            ),
        ],
      ),
    );
  }

  Widget _invoiceDetails(BuildContext context, ReceiveInvoiceData invoice) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          _RequestedAmount(
            amount: invoice.amount,
            editLabel: invoice.editLabel,
            editShortLabel: invoice.editShortLabel,
            onEdit: widget.onEditAmount,
          ),
          const Gap(BullSpacing.xxs),
          Semantics(
            button: true,
            label: invoice.feeDetailsLabel,
            child: BullSummaryRow(
              label: invoice.feesLabel,
              onTap: widget.onShowFees,
              value: switch (invoice.fees) {
                final fees? => BullAmount.signedSats(
                  fees.sats,
                  textAlign: TextAlign.end,
                  interactive: false,
                ),
                null => const BullShimmerLine(width: 90, height: 16),
              },
            ),
          ),
          if (invoice.note.isNotEmpty)
            BullSummaryRow.text(label: invoice.noteLabel, value: invoice.note),
          BullSummaryRow(
            label: invoice.netLabel,
            total: true,
            value: switch (invoice.net) {
              final net? => _ReceiveAmountValue(net),
              null => const BullShimmerLine(width: 90, height: 16),
            },
          ),
          if (widget.disclosure case final disclosure?) ...[
            const Gap(BullSpacing.xxs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: disclosure,
            ),
          ],
        ],
      );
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

typedef ReceiveFeeData = ({String label, ReceiveAmountData amount});

/// The fee breakdown sheet (prototype `r-ln-fees`). It can be rebuilt with
/// new amounts while open.
class ReceiveFeesSection extends StatelessWidget {
  static Future<void> show(BuildContext context, {required Widget child}) =>
      BullBottomSheet.show<void>(context: context, child: child);

  const ReceiveFeesSection({
    super.key,
    required this.title,
    required this.onClose,
    required this.pending,
    required this.fees,
    required this.explanation,
    required this.referenceLabel,
    required this.reference,
    required this.copyLabel,
    required this.onCopyReference,
    this.total,
    this.closeLabel,
  });

  final String title;
  final VoidCallback onClose;
  final bool pending;
  final List<ReceiveFeeData> fees;

  /// The sum, closing the list with an ink rule.
  final ReceiveFeeData? total;
  final String explanation;
  final String referenceLabel;
  final String? reference;
  final String copyLabel;
  final VoidCallback? onCopyReference;

  /// Label of the Close button at the foot; without it the sheet closes from
  /// its grab handle or scrim only.
  final String? closeLabel;

  @override
  Widget build(BuildContext context) {
    final total = this.total;
    final reference = this.reference;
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
            child: Text(title, style: context.bullType.sheetTitle),
          ),
          const Gap(BullSpacing.sm),
          if (pending) const BullShimmerLine(width: 90, height: 16),
          // Sats only (prototype `r-ln-fees`): the fees are small and exact.
          for (final fee in fees)
            BullSummaryRow(label: fee.label, value: _sats(fee.amount)),
          if (total != null)
            BullSummaryRow(
              label: total.label,
              total: true,
              value: _sats(total.amount),
            ),
          if (reference != null && reference.isNotEmpty)
            Semantics(
              button: true,
              label: '$copyLabel $referenceLabel',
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
            explanation,
            textAlign: TextAlign.start,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          if (closeLabel case final label?) ...[
            const Gap(BullSpacing.md),
            BullButton.secondary(
              label: label,
              uppercase: true,
              onPressed: onClose,
            ),
          ],
        ],
      ),
    );
  }
}

Widget _sats(ReceiveAmountData amount) => BullAmount.signedSats(
  amount.sats,
  textAlign: TextAlign.end,
  interactive: false,
);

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
      BullFiatEquivalent(amount.fiat),
    ],
  );
}
