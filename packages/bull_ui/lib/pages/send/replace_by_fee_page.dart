import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ReplaceByFeeCustomFeeData = ({
  String initialValue,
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

/// Review the original fee and choose a replacement. The custom editor is
/// supplied by the caller, which owns fee validation and broadcast.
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(BullUiLocalizations.of(context).replaceByFeeScreenTitle),
      leading: IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: onBack,
        icon: const Icon(Icons.arrow_back),
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          trigger: loading,
          backgroundColor: context.bull.surface,
          foregroundColor: context.bull.primary,
        ),
      ),
    ),
    body: BullKeyboardActions(
      doneText: BullUiLocalizations.of(context).doneButton,
      disableScroll: true,
      child: switch ((options, error)) {
        (final data?, _) => _review(context, data),
        (null, final message?) => _blockingError(context, message),
        (null, null) => const SizedBox.shrink(),
      },
    ),
  );

  Widget _blockingError(BuildContext context, ReplaceByFeeIssue issue) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _errorText(context, issue),
              if (support case final action?) ...[
                const Gap(24),
                action(
                  BullUiLocalizations.of(context).replaceByFeeReportToSupport,
                ),
              ],
            ],
          ),
        ),
      );

  Widget _review(BuildContext context, ReplaceByFeeOptionsData data) =>
      SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              _originalTransaction(context),
              const Gap(16),
              SafeArea(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Gap(16),
                      _FastestTile(data: data),
                      const Gap(16),
                      _CustomFeeTile(data: data.customFee),
                    ],
                  ),
                ),
              ),
              if (error case final message?) ...[
                const Gap(16),
                _errorText(context, message),
                const Gap(16),
              ],
              BullButton.primary(
                label: BullUiLocalizations.of(context)
                    .replaceByFeeBroadcastButton,
                onPressed: onBroadcast,
              ),
            ],
          ),
        ),
      );

  Widget _errorText(BuildContext context, ReplaceByFeeIssue issue) => BullText(
    switch (issue) {
      ReplaceByFeeIssue.busy => BullUiLocalizations.of(context).walletSpendBusy,
      ReplaceByFeeIssue.awaitingObservation => BullUiLocalizations.of(
        context,
      ).walletSpendAwaitingObservation,
      ReplaceByFeeIssue.noRateSelected => BullUiLocalizations.of(
        context,
      ).replaceByFeeErrorNoFeeRateSelected,
      ReplaceByFeeIssue.rateTooLow => BullUiLocalizations.of(
        context,
      ).replaceByFeeErrorFeeRateTooLow,
      ReplaceByFeeIssue.manipulated => BullUiLocalizations.of(
        context,
      ).replaceByFeeManipulatedTransaction,
      ReplaceByFeeIssue.unverifiable => BullUiLocalizations.of(
        context,
      ).replaceByFeeUnverifiableTransaction,
      ReplaceByFeeIssue.unexpected => BullUiLocalizations.of(
        context,
      ).oopsSomethingWentWrong,
    },
    style: context.bullType.body,
    color: context.bull.error,
  );

  Widget _originalTransaction(BuildContext context) => Material(
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(context.bullShapes.card),
      side: BorderSide(color: context.bull.cardBorder),
    ),
    clipBehavior: Clip.hardEdge,
    color: context.bull.cardBackground,
    child: Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullText(
            BullUiLocalizations.of(context)
                .replaceByFeeOriginalTransactionTitle,
            style: context.bullType.subtitle.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(16),
          BullText(
            BullUiLocalizations.of(context).replaceByFeeFeeRateDisplay(
              originalSatPerVbyte.toStringAsFixed(1),
            ),
            style: context.bullType.caption,
          ),
        ],
      ),
    ),
  );
}

/// The state glyph of a fee choice: a filled radio when chosen and an empty
/// one otherwise, with the idle ring in a muted text colour that keeps 3:1
/// against the card on both themes.
class _RadioGlyph extends StatelessWidget {
  const _RadioGlyph({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Icon(
      selected
          ? Icons.radio_button_checked_outlined
          : Icons.radio_button_unchecked,
      color: selected ? context.bull.primaryText : context.bull.textMuted,
    ),
  );
}

class _FastestTile extends StatelessWidget {
  const _FastestTile({required this.data});

  final ReplaceByFeeOptionsData data;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    checked: data.fastestSelected,
    inMutuallyExclusiveGroup: true,
    child: InkWell(
      radius: 2,
      onTap: () {
        FocusScope.of(context).unfocus();
        data.onSelectFastest();
      },
      child: Material(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          side: BorderSide(
            color: data.fastestSelected
                ? context.bull.primaryText
                : context.bull.cardBorder,
            width: data.fastestSelected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.hardEdge,
        color: context.bull.cardBackground,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BullText(
                      BullUiLocalizations.of(context).replaceByFeeFastestTitle,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Gap(4),
                    BullText(
                      BullUiLocalizations.of(context)
                          .replaceByFeeFastestDescription,
                      style: context.bullType.caption,
                    ),
                    const Gap(2),
                    BullText(
                      BullUiLocalizations.of(context)
                          .replaceByFeeFeeRateDisplay(
                            data.fastestSatPerVbyte.toStringAsFixed(1),
                          ),
                      style: context.bullType.caption,
                    ),
                  ],
                ),
              ),
              _RadioGlyph(selected: data.fastestSelected),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CustomFeeTile extends StatefulWidget {
  const _CustomFeeTile({required this.data});

  final ReplaceByFeeCustomFeeData data;

  @override
  State<_CustomFeeTile> createState() => _CustomFeeTileState();
}

class _CustomFeeTileState extends State<_CustomFeeTile> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.data.initialValue,
  );
  final FocusNode _localFocus = FocusNode();

  FocusNode get _focusNode => widget.data.focusNode ?? _localFocus;

  @override
  void dispose() {
    _controller.dispose();
    _localFocus.dispose();
    super.dispose();
  }

  void _selectAndValidate() {
    _focusNode.requestFocus();
    widget.data.onChanged(_controller.text);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_focusNode, _controller]),
    builder: (context, _) => _buildTile(context),
  );

  Widget _buildTile(BuildContext context) {
    final data = widget.data;
    final copy = BullUiLocalizations.of(context);
    final selected = data.selected || _focusNode.hasFocus;
    final preview = data.previewFor(_controller.text);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(context.bullShapes.input),
      borderSide: BorderSide(color: context.bull.border),
    );
    return Semantics(
      button: true,
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        radius: 2,
        onTap: _selectAndValidate,
        child: Material(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.bullShapes.card),
            side: BorderSide(
              color: selected
                  ? context.bull.primaryText
                  : context.bull.cardBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          color: context.bull.cardBackground,
          clipBehavior: Clip.hardEdge,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          BullText(
                            copy.sendCustomFee,
                            style: context.bullType.subtitle.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (preview != null) ...[
                            const Gap(2),
                            BullText(
                              '${preview.satPerVbyte} ${copy.sendSatsPerVB}',
                              style: context.bullType.caption,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Gap(8),
                    _RadioGlyph(selected: selected),
                  ],
                ),
                const Gap(8),
                TextFormField(
                  controller: _controller,
                  focusNode: _focusNode,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    BullAmountInputFormatter('sat/vByte', maxDecimals: 2),
                  ],
                  style: TextStyle(color: context.bull.onSurface),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: context.bull.surfaceContainer,
                    border: border,
                    enabledBorder: border,
                    disabledBorder: border.copyWith(
                      borderSide: BorderSide(
                        color: context.bull.border.withValues(alpha: 0.5),
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    hintText: copy.sendEnterRelativeFee,
                    hintStyle: context.bullType.body.copyWith(
                      color: context.bull.onSurface,
                    ),
                    suffixText: copy.sendSatsPerVB,
                    suffixStyle: context.bullType.body.copyWith(
                      color: context.bull.onSurface,
                    ),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onTap: _selectAndValidate,
                  onChanged: data.onChanged,
                ),
                if (preview?.warning case final warning?) ...[
                  const Gap(8),
                  BullText(
                    switch (warning) {
                      ReplaceByFeeRateWarning.belowFloor =>
                        copy.sendBelowMinFeeRateError,
                      ReplaceByFeeRateWarning.subSatoshi =>
                        copy.sendSubSatVbyteWarning,
                    },
                    style: context.bullType.caption.copyWith(
                      color: warning == ReplaceByFeeRateWarning.belowFloor
                          ? context.bull.error
                          : context.bull.warning,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
