import '../generated/l10n/send_localizations.dart' show SendLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:fees_pages/fees_pages.dart'
    show CustomFeeInput, FeeChoiceControl;
import 'package:material_ui/material_ui.dart';

typedef ReplaceByFeeCustomFeeData = ({
  String initialValue,
  String minimumRate,
  bool selected,
  FocusNode? focusNode,
  ReplaceByFeeRatePreview? Function(String) previewFor,
  ValueChanged<String> onChanged,
});

typedef ReplaceByFeeRatePreview = ({
  double satPerVbyte,
  ReplaceByFeeRateWarning? warning,
});

enum ReplaceByFeeRateWarning { belowFloor, subSatoshi }

enum ReplaceByFeeIssue {
  busy,
  awaitingObservation,
  noRateSelected,
  rateTooLow,
  manipulated,
  unverifiable,
  unexpected,
}

typedef ReplaceByFeeOptionsData = ({
  double fastestSatPerVbyte,
  bool fastestSelected,
  VoidCallback onSelectFastest,
  ReplaceByFeeCustomFeeData customFee,
});

/// Review the original fee and choose a replacement. The caller owns fee
/// validation and broadcast.
class ReplaceByFeePage extends StatelessWidget {
  const ReplaceByFeePage({
    super.key,
    required this.originalSatPerVbyte,
    required this.onBack,
    required this.loading,
    this.onBroadcast,
    this.options,
    this.error,
    this.support,
  });

  final double originalSatPerVbyte;
  final VoidCallback onBack;
  final bool loading;
  final VoidCallback? onBroadcast;
  final ReplaceByFeeOptionsData? options;
  final ReplaceByFeeIssue? error;
  final Widget Function(String label)? support;

  @override
  Widget build(BuildContext context) {
    final copy = SendLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(copy.replaceByFeeScreenTitle),
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: BullFadingLinearProgress(trigger: loading),
        ),
      ),
      body: BullKeyboardActions(
        doneText: copy.doneButton,
        disableScroll: true,
        child: switch ((options, error)) {
          (final data?, _) => _review(context, copy, data),
          (null, final message?) => _blockingError(context, copy, message),
          (null, null) => const SizedBox.shrink(),
        },
      ),
    );
  }

  Widget _blockingError(
    BuildContext context,
    SendLocalizations copy,
    ReplaceByFeeIssue issue,
  ) => Center(
    child: Padding(
      padding: const EdgeInsets.all(BullSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _errorText(context, copy, issue),
          if (support case final action?) ...[
            const Gap(BullSpacing.lg),
            action(copy.replaceByFeeReportToSupport),
          ],
        ],
      ),
    ),
  );

  Widget _review(
    BuildContext context,
    SendLocalizations copy,
    ReplaceByFeeOptionsData data,
  ) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(BullSpacing.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _originalTransaction(context, copy),
          const Gap(BullSpacing.lg),
          _FeeChoices(data: data),
          if (error case final issue?) ...[
            const Gap(BullSpacing.md),
            _errorText(context, copy, issue),
          ],
          const Gap(BullSpacing.lg),
          BullButton.primary(
            label: copy.replaceByFeeBroadcastButton,
            onPressed: onBroadcast,
          ),
        ],
      ),
    ),
  );

  Widget _errorText(
    BuildContext context,
    SendLocalizations copy,
    ReplaceByFeeIssue issue,
  ) => BullText(
    switch (issue) {
      ReplaceByFeeIssue.busy => copy.walletSpendBusy,
      ReplaceByFeeIssue.awaitingObservation =>
        copy.walletSpendAwaitingObservation,
      ReplaceByFeeIssue.noRateSelected =>
        copy.replaceByFeeErrorNoFeeRateSelected,
      ReplaceByFeeIssue.rateTooLow => copy.replaceByFeeErrorFeeRateTooLow,
      ReplaceByFeeIssue.manipulated => copy.replaceByFeeManipulatedTransaction,
      ReplaceByFeeIssue.unverifiable =>
        copy.replaceByFeeUnverifiableTransaction,
      ReplaceByFeeIssue.unexpected => copy.oopsSomethingWentWrong,
    },
    style: context.bullType.body,
    color: context.bull.error,
  );

  Widget _originalTransaction(BuildContext context, SendLocalizations copy) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullSectionHeader(title: copy.replaceByFeeOriginalTransactionTitle),
          const Gap(BullSpacing.xs),
          BullText(
            copy.replaceByFeeFeeRateDisplay(
              originalSatPerVbyte.toStringAsFixed(1),
            ),
            style: context.bullType.body,
          ),
        ],
      );
}

enum _FeeChoice { fastest, custom }

class _FeeChoices extends StatefulWidget {
  const _FeeChoices({required this.data});

  final ReplaceByFeeOptionsData data;

  @override
  State<_FeeChoices> createState() => _FeeChoicesState();
}

class _FeeChoicesState extends State<_FeeChoices> {
  String? _draft;

  @override
  Widget build(BuildContext context) {
    final copy = SendLocalizations.of(context);
    final data = widget.data;
    final custom = data.customFee;
    final value = _draft ?? custom.initialValue;
    final preview = custom.previewFor(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeeChoiceControl(
          choices: {
            _FeeChoice.fastest: copy.replaceByFeeFastestTitle,
            _FeeChoice.custom: copy.sendCustomFee,
          },
          selected: data.fastestSelected
              ? _FeeChoice.fastest
              : _FeeChoice.custom,
          onSelected: (choice) {
            if (choice == _FeeChoice.fastest) {
              FocusScope.of(context).unfocus();
              data.onSelectFastest();
            } else if (data.fastestSelected) {
              custom.onChanged(value);
            }
          },
        ),
        const Gap(BullSpacing.sm),
        if (custom.selected) ...[
          CustomFeeInput(
            label: copy.coreScreensFeeRateLabel,
            value: value,
            unit: copy.sendSatsPerVB,
            focusNode: custom.focusNode,
            error: switch (preview?.warning) {
              ReplaceByFeeRateWarning.belowFloor => copy.sendCustomMinimumRate(
                custom.minimumRate,
              ),
              _ when preview == null && value.isNotEmpty =>
                copy.sendCustomInvalid,
              _ => null,
            },
            onChanged: (text) {
              setState(() => _draft = text);
              custom.onChanged(text);
            },
          ),
          if (preview?.warning == ReplaceByFeeRateWarning.subSatoshi) ...[
            const Gap(BullSpacing.xs),
            BullText(
              copy.sendSubSatVbyteWarning,
              style: context.bullType.caption.copyWith(
                color: context.bull.warning,
              ),
            ),
          ],
        ] else ...[
          BullText(
            copy.replaceByFeeFastestDescription,
            style: context.bullType.caption,
          ),
          BullText(
            copy.replaceByFeeFeeRateDisplay(
              data.fastestSatPerVbyte.toStringAsFixed(1),
            ),
            style: context.bullType.caption,
          ),
        ],
      ],
    );
  }
}
