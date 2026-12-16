import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'receive_scaffold_page.dart' show ReceiveTopBar;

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
}

/// The QR step of the receive flow. Payload construction, routing, clipboard
/// operations and feature-owned viewers remain with the caller.
class ReceiveQrPage extends StatefulWidget {
  const ReceiveQrPage({
    super.key,
    required this.isLightning,
    required this.qrPayload,
    required this.enlargeLabel,
    required this.addressLabel,
    required this.addressText,
    required this.copyAddressLabel,
    required this.address,
    required this.onOpenAddress,
    required this.onCopyAddress,
    this.onEnlarge,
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
  });

  final bool isLightning;
  final String qrPayload;
  final String enlargeLabel;
  final String addressLabel;
  final String addressText;
  final String copyAddressLabel;
  final Widget address;
  final VoidCallback onOpenAddress;
  final VoidCallback onCopyAddress;
  final VoidCallback? onEnlarge;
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

  @override
  State<ReceiveQrPage> createState() => _ReceiveQrPageState();
}

class _ReceiveQrPageState extends State<ReceiveQrPage> {
  String? _acceptedSwapId;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            widget.isLightning ? 16 : 24,
            16,
            16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?widget.orderReview,
              _qrDetails(context),
              const Gap(16),
              if (widget.invoice case final invoice?)
                _invoiceDetails(context, invoice)
              else ...[
                if (widget.amountLabel case final label?)
                  Text(
                    label,
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                const Gap(6),
                ?widget.amountInput,
              ],
            ],
          ),
        ),
      ),
      if (widget.advancedSettings case final settings? when !widget.isLightning)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: settings,
        ),
    ],
  );

  Widget _warnings(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      for (final warning in widget.warnings)
        BullInfoCard(
          title: warning.title,
          description: warning.description,
          tagColor: context.bull.error,
          bgColor: context.bull.errorContainer,
        ),
    ],
  );

  Widget _qrDetails(BuildContext context) {
    final warningId = widget.warningId;
    final warned = warningId != null && widget.warnings.isNotEmpty;
    if (warned && warningId != _acceptedSwapId) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          _warnings(context),
          if (widget.showInvoiceAnywayLabel case final label?)
            BullButton.secondary(
              label: label,
              onPressed: () => setState(() => _acceptedSwapId = warningId),
            ),
        ],
      );
    }
    final qrSize = widget.isLightning ? 217.0 : 240.0;
    if (widget.addressFailure case final failure?) {
      return Column(
        children: [
          Text(failure, style: context.bullType.body),
          if (widget.retryLabel case final label?)
            BullButton.secondary(label: label, onPressed: widget.onRetry),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (warned) ...[_warnings(context), const Gap(16)],
        Center(
          child: Semantics(
            container: true,
            button: true,
            enabled: widget.onEnlarge != null,
            label: widget.enlargeLabel,
            onTap: widget.onEnlarge,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: widget.onEnlarge,
              child: widget.qrPayload.isEmpty
                  ? BullShimmerBox(width: qrSize, height: qrSize)
                  : SizedBox.square(
                      dimension: qrSize,
                      child: BullQrCode(data: widget.qrPayload, size: qrSize),
                    ),
            ),
          ),
        ),
        const Gap(16),
        ExcludeSemantics(
          child: Text(
            widget.addressLabel,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          ),
        ),
        const Gap(6),
        SizedBox(
          height: 56,
          child: Semantics(
            container: true,
            button: true,
            focusable: true,
            label: widget.addressLabel,
            value: widget.addressText,
            onTap: widget.onOpenAddress,
            onLongPress: widget.onCopyAddress,
            customSemanticsActions: {
              CustomSemanticsAction(label: widget.copyAddressLabel):
                  widget.onCopyAddress,
            },
            excludeSemantics: true,
            child: BullBorderedTile(
              backgroundColor: context.bull.surface,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              onTap: widget.onOpenAddress,
              onLongPress: widget.onCopyAddress,
              child: Align(
                alignment: Alignment.centerLeft,
                child: widget.address,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _invoiceDetails(BuildContext context, ReceiveInvoiceData invoice) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ReceiveInvoiceRow(
            label: invoice.amountLabel,
            value: _ReceiveAmountValue(invoice.amount),
            action: BullFieldAction(
              label: invoice.editLabel,
              onPressed: widget.onEditAmount,
              icon: BullIcons.edit,
            ),
          ),
          _ReceiveInvoiceRow(
            label: invoice.feesLabel,
            value: switch (invoice.fees) {
              final fees? => _ReceiveAmountValue(fees),
              null => const BullShimmerLine(width: 90, height: 16),
            },
            action: BullFieldAction(
              label: invoice.feeDetailsLabel,
              onPressed: widget.onShowFees,
              icon: BullIcons.chevronRight,
            ),
            onTap: widget.onShowFees,
          ),
          _ReceiveInvoiceRow(
            label: invoice.netLabel,
            value: switch (invoice.net) {
              final net? => _ReceiveAmountValue(
                net,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              null => const BullShimmerLine(width: 90, height: 16),
            },
          ),
          if (invoice.note.isNotEmpty)
            _ReceiveInvoiceRow(
              label: invoice.noteLabel,
              value: Text(invoice.note, textAlign: TextAlign.end),
            ),
          if (widget.disclosure case final disclosure?) ...[
            Container(color: context.bull.surface, height: 1),
            disclosure,
          ],
        ],
      );
}

typedef ReceiveFeeData = ({String label, ReceiveAmountData amount});

/// The fee breakdown sheet. It can be rebuilt with new amounts while open.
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
  });

  final String title;
  final VoidCallback onClose;
  final bool pending;
  final List<ReceiveFeeData> fees;
  final String explanation;
  final String referenceLabel;
  final String? reference;
  final String copyLabel;
  final VoidCallback? onCopyReference;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReceiveTopBar(title: title, onClose: onClose),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pending) const BullShimmerLine(width: 90, height: 16),
            for (final fee in fees)
              _ReceiveInvoiceRow(
                label: fee.label,
                value: _ReceiveAmountValue(fee.amount),
              ),
            const Gap(12),
            Text(
              explanation,
              textAlign: TextAlign.start,
              style: context.bullType.caption.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ],
        ),
        _ReceiveInvoiceRow(
          label: referenceLabel,
          value: Text(
            reference ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: context.bullType.body,
          ),
          action: BullFieldAction(
            label: copyLabel,
            onPressed: onCopyReference,
            icon: BullIcons.contentCopy,
          ),
        ),
      ],
    ),
  );
}

class _ReceiveAmountValue extends StatelessWidget {
  const _ReceiveAmountValue(this.amount, {this.style});

  final ReceiveAmountData amount;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min,
    children: [
      BullAmount.signedSats(
        amount.sats,
        textAlign: TextAlign.end,
        style: style,
        interactive: false,
      ),
      BullFiatEquivalent(amount.fiat),
    ],
  );
}

/// A value ends at its action, or at the row's edge when it has none.
class _ReceiveInvoiceRow extends StatelessWidget {
  const _ReceiveInvoiceRow({
    required this.label,
    required this.value,
    this.action,
    this.onTap,
  });

  final String label;
  final Widget value;
  final Widget? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    // The adjacent, named field action opens the same details.
    excludeFromSemantics: true,
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsetsDirectional.only(end: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.bull.outline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.label.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                  ),
                  const Gap(8),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 2 / 3,
                    ),
                    child: value,
                  ),
                ],
              ),
            ),
          ),
          if (action case final action?) ...[
            const Gap(8),
            SizedBox(width: 48, height: 48, child: action),
          ],
        ],
      ),
    ),
  );
}
