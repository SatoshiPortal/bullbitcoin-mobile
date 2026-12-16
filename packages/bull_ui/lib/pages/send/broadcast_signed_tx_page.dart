import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show Err;

/// Paste a signed transaction, review it, or show the broadcast confirmation.
class BroadcastSignedTxPage extends StatelessWidget {
  const BroadcastSignedTxPage({
    super.key,
    required this.title,
    required this.pasteHint,
    required this.cameraLabel,
    required this.nfcLabel,
    required this.pushTxLabel,
    required this.broadcastLabel,
    required this.doneLabel,
    required this.onBack,
    required this.onPaste,
    required this.onCamera,
    required this.onNfc,
    required this.onScanPushTx,
    required this.onDone,
    this.review,
    this.successImage,
    this.error,
    this.showPushTx = false,
    this.onSharePushTx,
    this.onBroadcast,
    this.broadcastingLabel,
  });

  final String title;
  final String pasteHint;
  final String cameraLabel;
  final String nfcLabel;
  final String pushTxLabel;
  final String broadcastLabel;
  final String doneLabel;
  final VoidCallback onBack;
  final ValueChanged<String> onPaste;
  final VoidCallback? onCamera;
  final VoidCallback? onNfc;
  final VoidCallback? onScanPushTx;
  final VoidCallback onDone;
  final Widget? review;
  final ImageProvider? successImage;
  final String? error;
  final bool showPushTx;
  final VoidCallback? onSharePushTx;
  final VoidCallback? onBroadcast;
  final String? broadcastingLabel;

  @override
  Widget build(BuildContext context) {
    final reviewing = review != null;
    final entering = !reviewing && successImage == null;

    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: title, onBack: onBack),
      ),
      // Pin actions so the review error does not move them.
      bottomNavigationBar: entering
          ? SafeArea(child: _inputActions())
          : reviewing
          ? SafeArea(child: _broadcastActions())
          : const SizedBox.shrink(),
      body: SingleChildScrollView(
        child: Column(
          children: [
            if (entering)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: BullPasteInput(
                  text: '',
                  hint: pasteHint,
                  onChanged: onPaste,
                ),
              ),
            ?review,
            if (error case final message? when successImage == null) ...[
              const Gap(16),
              if (reviewing)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: context.appColors.error,
                        size: 20,
                      ),
                      const Gap(8),
                      Expanded(child: _errorText(context, message)),
                    ],
                  ),
                )
              else
                _errorText(context, message),
            ],
            if (successImage case final image?) ...[
              BullSuccessAnimation(image: image),
              Padding(
                padding: const EdgeInsets.only(left: 100, right: 100),
                child: BullButton.primary(label: doneLabel, onPressed: onDone),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _errorText(BuildContext context, String message) => BullText(
    message,
    style: context.bullType.body,
    color: context.appColors.error,
  );

  Widget _inputActions() => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullButton.secondary(
          label: cameraLabel,
          onPressed: onCamera,
          iconData: Icons.qr_code_scanner,
        ),
        const Gap(8),
        BullButton.secondary(
          label: nfcLabel,
          onPressed: onNfc,
          iconData: Icons.nfc,
        ),
        const Gap(8),
        BullButton.secondary(
          label: pushTxLabel,
          onPressed: onScanPushTx,
          iconData: Icons.contactless_outlined,
        ),
      ],
    ),
  );

  Widget _broadcastActions() => Padding(
    padding: const EdgeInsets.all(BullSpacing.page),
    child: switch (broadcastingLabel) {
      final label? => Semantics(
        label: label,
        liveRegion: true,
        child: const BullShimmerLine(height: BullSizes.button),
      ),
      null => BullActionStack(
        primary: BullStackAction(label: broadcastLabel, onPressed: onBroadcast),
        secondary: [
          if (showPushTx)
            BullStackAction(label: pushTxLabel, onPressed: onSharePushTx),
        ],
      ),
    },
  );
}

typedef BroadcastReviewHeroData = ({
  String amount,
  String? unit,
  String? unitTooltip,
  VoidCallback? onUnitTap,
  BullAmountSign sign,
  String? fiat,
  String? status,
});

typedef BroadcastReviewIdentifier = ({
  String label,
  String value,
  String? detail,
  bool isTransactionId,
  bool isAddress,
  VoidCallback? onOpen,
});

typedef BroadcastReviewFact = ({String label, String value});

typedef BroadcastReviewFees = ({
  String label,
  String? value,
  String unavailable,
  String sheetTitle,
  String networkFeesLabel,
  String totalFeesLabel,
  String explanation,
});

typedef BroadcastReviewDetails = ({
  BroadcastReviewIdentifier transactionId,
  BroadcastReviewFact? source,
  List<BroadcastReviewIdentifier> inputs,
  List<BroadcastReviewIdentifier> recipients,
  BroadcastReviewIdentifier? change,
  BroadcastReviewFact? rate,
  BroadcastReviewFees fees,
  BroadcastReviewFact? totalDebited,
  String unknown,
  String copiedMessage,
  String shareLabel,
  String failureMessage,
});

/// Shared presentation for the signed-transaction review section.
class BroadcastTransactionReview extends StatelessWidget {
  final bool initial;
  final bool loading;
  final String loadingLabel;
  final String? errorMessage;
  final Widget? topWidget;
  final BroadcastReviewHeroData? hero;
  final BroadcastReviewDetails? details;
  final Widget? feePriorityWidget;
  final String? outputsExceedInputsWarning;
  final String? changeOutputUnknownWarning;

  const BroadcastTransactionReview({
    super.key,
    this.initial = false,
    this.loading = false,
    this.loadingLabel = '',
    this.errorMessage,
    this.topWidget,
    this.hero,
    this.details,
    this.feePriorityWidget,
    this.outputsExceedInputsWarning,
    this.changeOutputUnknownWarning,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(BullSpacing.page),
    child: initial
        ? const SizedBox.shrink()
        : loading
        ? Semantics(
            label: loadingLabel,
            liveRegion: true,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: BullSpacing.md,
              children: [
                BullShimmerLine(width: 190, height: 44),
                BullShimmerLine(),
                BullShimmerLine(),
                BullShimmerLine(),
              ],
            ),
          )
        : errorMessage != null
        ? BullNotice(
            body: errorMessage ?? '',
            tone: BullNoticeTone.error,
            tinted: true,
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (topWidget case final widget?) ...[
                widget,
                const Gap(BullSpacing.md),
              ],
              if (hero case final data?) ...[
                BullAmountHero(
                  amount: data.amount,
                  unit: data.unit,
                  unitTooltip: data.unitTooltip,
                  onUnitTap: data.onUnitTap,
                  sign: data.sign,
                  fiat: data.fiat,
                  status: data.status,
                ),
                const Gap(BullSpacing.lg),
              ],
              if (details case final data?) _details(context, data),
              ?feePriorityWidget,
              if (outputsExceedInputsWarning case final warning?) ...[
                const Gap(BullSpacing.md),
                BullNotice(
                  body: warning,
                  tone: BullNoticeTone.error,
                  tinted: true,
                ),
              ],
              if (changeOutputUnknownWarning case final warning?) ...[
                const Gap(BullSpacing.md),
                BullNotice(body: warning),
              ],
            ],
          ),
  );

  Widget _details(BuildContext context, BroadcastReviewDetails data) =>
      BullDetailsTable(
        framed: false,
        items: [
          _identifier(context, data, data.transactionId),
          if (data.source case final source?) _fact(source),
          for (final row in data.inputs) _identifier(context, data, row),
          for (final row in data.recipients) _identifier(context, data, row),
          if (data.change case final row?) _identifier(context, data, row),
          if (data.rate case final rate?) _fact(rate),
          _fees(context, data.fees),
          if (data.totalDebited case final total?) _fact(total),
        ],
      );

  Widget _fact(BroadcastReviewFact fact) => BullDetailsTableItem(
    label: fact.label,
    mutedLabel: true,
    displayWidget: Text(fact.value, textAlign: TextAlign.end),
  );

  Widget _identifier(
    BuildContext context,
    BroadcastReviewDetails data,
    BroadcastReviewIdentifier row,
  ) {
    final shortened = bullShortIdentifier(row.value);
    final name = '${row.label}: $shortened';
    final open =
        row.onOpen ??
        (row.isTransactionId || row.isAddress
            ? () => BullBottomSheet.show<void>(
                context: context,
                child: BullIdentifierSheet(
                  title: row.label,
                  value: row.value,
                  copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
                  copiedMessage: data.copiedMessage,
                  splitTransactionId: row.isTransactionId,
                  shareLabel: data.shareLabel,
                  onShare: () async {
                    final result = await BullIdentifierShare.share(
                      context,
                      row.value,
                    );
                    if (result case Err() when context.mounted) {
                      BullSnackBar.show(context, message: data.failureMessage);
                    }
                  },
                ),
              )
            : null);
    final value = row.value.isEmpty
        ? Text(data.unknown, textAlign: TextAlign.end)
        : open == null
        ? BullCopyValue(
            value: row.value,
            text: shortened,
            textAlign: TextAlign.end,
            semanticsLabel: name,
            copiedMessage: data.copiedMessage,
          )
        : BullTextLink(
            text: shortened,
            textAlign: TextAlign.end,
            semanticsLabel: name,
            onTap: open,
          );
    return BullDetailsTableItem(
      label: row.label,
      mutedLabel: true,
      displayWidget: switch (row.detail) {
        final detail? => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            value,
            Text(detail, textAlign: TextAlign.end),
          ],
        ),
        null => value,
      },
    );
  }

  Widget _fees(BuildContext context, BroadcastReviewFees fees) {
    final amount = fees.value;
    if (amount == null) {
      return _fact((label: fees.label, value: fees.unavailable));
    }
    return BullDetailsTableItem(
      label: fees.label,
      mutedLabel: true,
      displayWidget: BullTextLink(
        text: amount,
        textAlign: TextAlign.end,
        semanticsLabel: '${fees.label}: $amount',
        onTap: () => BullBottomSheet.show<void>(
          context: context,
          child: BullFeeSheet(
            title: fees.sheetTitle,
            rows: [BullFeeLine(label: fees.networkFeesLabel, value: amount)],
            total: BullFeeLine(label: fees.totalFeesLabel, value: amount),
            explanation: fees.explanation,
          ),
        ),
      ),
    );
  }
}
