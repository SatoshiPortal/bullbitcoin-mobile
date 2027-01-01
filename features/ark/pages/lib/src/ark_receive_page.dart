import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart' show KeyedSubtree;
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'ark_fiat.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;
import 'ark_request_failure.dart';
import 'ark_review_facts.dart';

class ArkReceiveAmountField extends StatefulWidget {
  final String input;
  final bool readOnly;
  final bool hasError;
  final ArkFiat? equivalent;
  final ValueChanged<String> onAmountChanged;

  const ArkReceiveAmountField({
    super.key,
    required this.input,
    required this.readOnly,
    this.hasError = false,
    required this.equivalent,
    required this.onAmountChanged,
  });

  @override
  State<ArkReceiveAmountField> createState() => _ArkReceiveAmountFieldState();
}

class _ArkReceiveAmountFieldState extends State<ArkReceiveAmountField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.input,
  );

  @override
  void didUpdateWidget(ArkReceiveAmountField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.input != oldWidget.input && widget.input != _controller.text) {
      _controller.text = widget.input;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BullAmountInput(
    hero: true,
    canonicalUnit: BitcoinUnit.sats,
    amountController: _controller,
    readOnly: widget.readOnly,
    hasError: widget.hasError,
    amountEquivalent: widget.equivalent?.text(context) ?? '',
    onEntryChanged: (entry) {
      if (entry.isEdit) widget.onAmountChanged(entry.sats?.toString() ?? '');
    },
  );
}

enum ArkReceiveDestinationKind { ark, lightning, unknown }

final class ArkReceiveData {
  final bool lightning;
  final bool loading;
  final String? destination;
  final ArkReceiveDestinationKind? destinationKind;
  final ArkRequestFailure? failure;
  final bool hidden;
  final int? feeSats;
  final int? netSats;
  final ArkFiat? netFiat;
  final DateTime? expiresAt;

  const ArkReceiveData({
    required this.lightning,
    required this.loading,
    required this.destination,
    required this.destinationKind,
    required this.failure,
    required this.hidden,
    this.feeSats,
    this.netSats,
    this.netFiat,
    this.expiresAt,
  });
}

class ArkReceivePage extends StatelessWidget {
  final ArkReceiveData data;
  final Widget? amountInput;
  final VoidCallback onBack;
  final ValueChanged<bool> onSelect;
  final VoidCallback? onGenerate;

  const ArkReceivePage({
    super.key,
    required this.data,
    required this.amountInput,
    required this.onBack,
    required this.onSelect,
    required this.onGenerate,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final destination = data.destination;
    final destinationLabel =
        data.destinationKind == ArkReceiveDestinationKind.lightning
        ? loc.arkReceiveInvoiceLabel
        : loc.arkReceiveAddressLabel;
    final qrLabel = switch (data.destinationKind) {
      ArkReceiveDestinationKind.ark => loc.arkAddress,
      ArkReceiveDestinationKind.lightning => loc.arkLightningInvoice,
      ArkReceiveDestinationKind.unknown || null => loc.arkUnknown,
    };
    final hasFacts =
        data.feeSats != null || data.netSats != null || data.expiresAt != null;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final showAmount = data.lightning && destination == null;
    final input = amountInput;
    final field = showAmount && input != null
        ? KeyedSubtree(key: const ValueKey('ark-receive-amount'), child: input)
        : null;
    return BullScaffold(
      backgroundColor: context.bull.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(
                top: BullSpacing.lg,
                bottom: BullSpacing.sm,
              ),
              child: BullTopBar(
                title: loc.arkReceive,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(loc.arkReceive, role: BullTextRole.subtitle),
                ),
                onBack: onBack,
              ),
            ),
            // The app's network switch, here Ark or Lightning.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
              child: BullSegmented(
                items: {loc.arkReceiveTabArk, loc.arkReceiveTabLightning},
                height: BullSpacing.xxl,
                initialValue: data.lightning
                    ? loc.arkReceiveTabLightning
                    : loc.arkReceiveTabArk,
                onSelected: (label) =>
                    onSelect(label == loc.arkReceiveTabLightning),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final padding = EdgeInsets.fromLTRB(
                    BullSpacing.md,
                    keyboard ? BullSpacing.xs : BullSpacing.lg,
                    BullSpacing.md,
                    keyboard ? BullSpacing.xs : BullSpacing.md,
                  );
                  return SingleChildScrollView(
                    reverse: keyboard && showAmount,
                    padding: padding,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight.isFinite
                            ? math.max(
                                0,
                                constraints.maxHeight - padding.vertical,
                              )
                            : 0,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: showAmount && !data.loading
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // An invoice needs its amount first.
                          if (!keyboard && field != null) ...[
                            field,
                            const Gap(BullSpacing.md),
                          ],
                          // Refused: why, in red, as the app shows it.
                          if (data.failure case final failure?) ...[
                            BullText(
                              failure.text(context),
                              role: BullTextRole.body,
                              fontWeight: FontWeight.w500,
                              color: context.bull.error,
                              textAlign: TextAlign.center,
                              maxLines: 5,
                            ),
                            const Gap(BullSpacing.md),
                          ],
                          // The QR, or its shimmer while the request is made.
                          if (data.destination != null || data.loading)
                            // The QR spans the content width.
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final side = constraints.maxWidth;
                                return destination == null
                                    ? BullShimmerBox(width: side, height: side)
                                    : SizedBox.square(
                                        key: const ValueKey('ark-receive-qr'),
                                        dimension: side,
                                        child: BullQrCode(
                                          data: destination,
                                          size: side,
                                          semanticsLabel: qrLabel,
                                          errorBuilder: (context) => Center(
                                            child: BullText(
                                              loc.arkUnavailable,
                                              role: BullTextRole.body,
                                              color: context.bull.error,
                                              textAlign: TextAlign.center,
                                            ),
                                          ),
                                        ),
                                      );
                              },
                            ),
                          if (data.destination case final destination?) ...[
                            const Gap(BullSpacing.md),
                            // As Receive: one line under the QR, a tap opens the whole value, a long press copies it.
                            BullValueLink(
                              textAlign: TextAlign.center,
                              value: destination,
                              semanticsLabel: destinationLabel,
                              copiedMessage: loc.arkCopied,
                              copyLabel: loc.arkCopy,
                            ),
                            if (hasFacts) ...[
                              const Gap(BullSpacing.md),
                              ArkReviewFacts(
                                children: [
                                  if (data.feeSats case final fee?)
                                    ArkReviewFact(
                                      label: loc.arkFeeInSats,
                                      value: data.hidden
                                          ? loc.arkHiddenAmount
                                          : fee.toString(),
                                    ),
                                  if (data.netSats case final net?)
                                    ArkReviewFact(
                                      label: loc.arkNetInSats,
                                      value: data.hidden
                                          ? loc.arkHiddenAmount
                                          : net.toString(),
                                      detail: switch (data.netFiat) {
                                        final fiat? when !data.hidden =>
                                          fiat.text(context, approximate: true),
                                        _ => null,
                                      },
                                    ),
                                  if (data.expiresAt case final expiry?)
                                    ArkReviewFact(
                                      label: loc.arkInvoiceExpires,
                                      value: expiry.toLocal().toString(),
                                    ),
                                ],
                              ),
                            ],
                          ],
                          if (keyboard && field != null) field,
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            // Lightning only: the invoice is made once its amount is typed.
            if (showAmount)
              BullPinnedActions.bar(
                actions: BullButton.primary(
                  label: loc.arkGenerate,
                  onPressed: onGenerate,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
