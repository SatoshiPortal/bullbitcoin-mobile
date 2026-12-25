import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'ark_fiat.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;
import 'ark_request_failure.dart';
import 'ark_review_facts.dart';

class ArkReceiveAmountField extends StatefulWidget {
  final String input;
  final bool readOnly;
  final ArkFiat? equivalent;
  final ValueChanged<String> onAmountChanged;

  const ArkReceiveAmountField({
    super.key,
    required this.input,
    required this.readOnly,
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
    canonicalUnit: BitcoinUnit.sats,
    amountController: _controller,
    framed: true,
    readOnly: widget.readOnly,
    amountEquivalent: widget.equivalent?.text(context, approximate: true) ?? '',
    onEntryChanged: (entry) =>
        widget.onAmountChanged(entry.sats?.toString() ?? ''),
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
  final ValueChanged<String> onCopy;
  final VoidCallback? onGenerate;

  const ArkReceivePage({
    super.key,
    required this.data,
    required this.amountInput,
    required this.onBack,
    required this.onSelect,
    required this.onCopy,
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
    return BullScaffold(
      backgroundColor: context.bull.background,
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.md,
                  BullSpacing.lg,
                  BullSpacing.md,
                  BullSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // An invoice needs its amount first.
                    if (data.lightning && data.destination == null) ...[
                      // The app's Lightning amount: its label, then the
                      // framed amount input with its fiat equivalent.
                      Text(loc.arkAmountLabel, style: context.bullType.body),
                      const Gap(6),
                      ?amountInput,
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
                      // As the app shows a receive address: its label, then
                      // one line in a bordered tile; a tap copies it.
                      Text(
                        destinationLabel,
                        style: context.bullType.body.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const Gap(6),
                      SizedBox(
                        height: 56,
                        child: Semantics(
                          button: true,
                          label: destination,
                          onTap: () => onCopy(destination),
                          excludeSemantics: true,
                          child: BullBorderedTile(
                            backgroundColor: context.bull.surface,
                            padding: const EdgeInsets.symmetric(
                              horizontal: BullSpacing.md,
                            ),
                            onTap: () => onCopy(destination),
                            onLongPress: () => onCopy(destination),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                destination,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.bullType.body.copyWith(
                                  decoration: TextDecoration.underline,
                                  decorationStyle: TextDecorationStyle.dotted,
                                ),
                              ),
                            ),
                          ),
                        ),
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
                                  final fiat? when !data.hidden => fiat.text(
                                    context,
                                    approximate: true,
                                  ),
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
                  ],
                ),
              ),
            ),
            // Lightning only: the invoice is made once its amount is typed.
            if (data.lightning && data.destination == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.md,
                  BullSpacing.sm,
                  BullSpacing.md,
                  BullSpacing.md,
                ),
                child: BullButton.primary(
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
