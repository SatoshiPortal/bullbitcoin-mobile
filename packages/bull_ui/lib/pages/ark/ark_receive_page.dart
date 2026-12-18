import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

class ArkReceiveAmountField extends StatelessWidget {
  final TextEditingController controller;
  final bool readOnly;
  final String equivalent;
  final ValueChanged<String> onAmountChanged;

  const ArkReceiveAmountField({
    super.key,
    required this.controller,
    required this.readOnly,
    required this.equivalent,
    required this.onAmountChanged,
  });

  @override
  Widget build(BuildContext context) => BullAmountInput(
    canonicalUnit: BitcoinUnit.sats,
    amountController: controller,
    framed: true,
    readOnly: readOnly,
    amountEquivalent: equivalent,
    onEntryChanged: (entry) => onAmountChanged(entry.sats?.toString() ?? ''),
  );
}

final class ArkReceiveData {
  final bool lightning;
  final bool loading;
  final String? destination;
  final String? failure;
  final String destinationLabel;
  final String qrLabel;

  const ArkReceiveData({
    required this.lightning,
    required this.loading,
    required this.destination,
    required this.failure,
    required this.destinationLabel,
    required this.qrLabel,
  });
}

final class ArkReceiveCopy {
  final String receive;
  final String receiveTabArk;
  final String receiveTabLightning;
  final String amountLabel;
  final String unavailable;
  final String generate;

  const ArkReceiveCopy({
    required this.receive,
    required this.receiveTabArk,
    required this.receiveTabLightning,
    required this.amountLabel,
    required this.unavailable,
    required this.generate,
  });
}

class ArkReceivePage extends StatelessWidget {
  final ArkReceiveData data;
  final ArkReceiveCopy copy;
  final Widget? amountInput;
  final Widget? facts;
  final VoidCallback onBack;
  final ValueChanged<bool> onSelect;
  final ValueChanged<String> onCopy;
  final VoidCallback? onGenerate;

  const ArkReceivePage({
    super.key,
    required this.data,
    required this.copy,
    required this.amountInput,
    required this.facts,
    required this.onBack,
    required this.onSelect,
    required this.onCopy,
    required this.onGenerate,
  });

  @override
  Widget build(BuildContext context) {
    final destination = data.destination;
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
                title: copy.receive,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(copy.receive, role: BullTextRole.subtitle),
                ),
                onBack: onBack,
              ),
            ),
            // The app's network switch, here Ark or Lightning.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
              child: BullSegmented(
                items: {copy.receiveTabArk, copy.receiveTabLightning},
                height: BullSpacing.xxl,
                initialValue: data.lightning
                    ? copy.receiveTabLightning
                    : copy.receiveTabArk,
                onSelected: (label) =>
                    onSelect(label == copy.receiveTabLightning),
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
                      Text(copy.amountLabel, style: context.bullType.body),
                      const Gap(6),
                      ?amountInput,
                      const Gap(BullSpacing.md),
                    ],
                    // Refused: why, in red, as the app shows it.
                    if (data.failure case final failure?) ...[
                      BullText(
                        failure,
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
                                    semanticsLabel: data.qrLabel,
                                    errorBuilder: (context) => Center(
                                      child: BullText(
                                        copy.unavailable,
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
                        data.destinationLabel,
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
                      if (facts case final rows?) ...[
                        const Gap(BullSpacing.md),
                        rows,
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
                  label: copy.generate,
                  onPressed: onGenerate,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
