import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ReplaceByFeeCustomFeeData = ({
  String title,
  String label,
  String hint,
  String suffix,
  String initialValue,
  bool selected,
  FocusNode? focusNode,
  String? warning,
  ValueChanged<String> onChanged,
});

typedef ReplaceByFeeOptionsData = ({
  String fastestTitle,
  String fastestDescription,
  String fastestRate,
  bool fastestSelected,
  VoidCallback onSelectFastest,
  ReplaceByFeeCustomFeeData customFee,
});

/// Review the original fee and choose a replacement. The custom editor is
/// supplied by the caller, which owns fee validation and broadcast.
class ReplaceByFeePage extends StatelessWidget {
  const ReplaceByFeePage({
    super.key,
    required this.title,
    required this.doneLabel,
    required this.originalTitle,
    required this.originalRate,
    required this.broadcastLabel,
    required this.backLabel,
    required this.onBack,
    required this.loading,
    this.onBroadcast,
    this.options,
    this.error,
    this.support,
  });

  final String title;
  final String doneLabel;
  final String originalTitle;
  final String originalRate;
  final String broadcastLabel;
  final String backLabel;
  final VoidCallback onBack;
  final bool loading;
  final VoidCallback? onBroadcast;
  final ReplaceByFeeOptionsData? options;
  final String? error;
  final Widget? support;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leading: IconButton(
        tooltip: backLabel,
        onPressed: onBack,
        icon: const Icon(Icons.arrow_back),
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          trigger: loading,
          backgroundColor: context.appColors.surface,
          foregroundColor: context.appColors.primary,
        ),
      ),
    ),
    body: BullKeyboardActions(
      doneText: doneLabel,
      disableScroll: true,
      child: switch ((options, error)) {
        (final data?, _) => _review(context, data),
        (null, final message?) => _blockingError(context, message),
        (null, null) => const SizedBox.shrink(),
      },
    ),
  );

  Widget _blockingError(BuildContext context, String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _errorText(context, message),
          if (support case final action?) ...[const Gap(24), action],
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
              BullButton.primary(label: broadcastLabel, onPressed: onBroadcast),
            ],
          ),
        ),
      );

  Widget _errorText(BuildContext context, String message) => BullText(
    message,
    style: context.bullType.body,
    color: context.appColors.error,
  );

  Widget _originalTransaction(BuildContext context) => Material(
    elevation: 1,
    borderRadius: BorderRadius.circular(context.bullShapes.card),
    clipBehavior: Clip.hardEdge,
    color: context.appColors.onSecondary,
    shadowColor: context.appColors.secondary,
    child: Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullText(
            originalTitle,
            style: context.bullType.subtitle.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(16),
          BullText(originalRate, style: context.bullType.caption),
        ],
      ),
    ),
  );
}

class _FastestTile extends StatelessWidget {
  const _FastestTile({required this.data});

  final ReplaceByFeeOptionsData data;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: data.fastestSelected,
    child: InkWell(
      radius: 2,
      onTap: data.onSelectFastest,
      child: Material(
        elevation: data.fastestSelected ? 4 : 1,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        clipBehavior: Clip.hardEdge,
        color: context.appColors.onSecondary,
        shadowColor: context.appColors.secondary,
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
                      data.fastestTitle,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Gap(4),
                    BullText(
                      data.fastestDescription,
                      style: context.bullType.caption,
                    ),
                    const Gap(2),
                    BullText(data.fastestRate, style: context.bullType.caption),
                  ],
                ),
              ),
              Icon(
                Icons.radio_button_checked_outlined,
                color: data.fastestSelected
                    ? context.appColors.primary
                    : context.appColors.surface,
              ),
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

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _selectAndValidate() {
    widget.data.focusNode?.requestFocus();
    widget.data.onChanged(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    return Material(
      elevation: data.selected ? 4 : 1,
      borderRadius: BorderRadius.circular(context.bullShapes.card),
      color: context.bull.onSecondary,
      shadowColor: context.bull.secondary,
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: _selectAndValidate,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    selected: data.selected,
                    child: Text(
                      data.title,
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.radio_button_checked_outlined,
                    color: data.selected
                        ? context.bull.primary
                        : context.bull.surface,
                  ),
                ],
              ),
              const Gap(8),
              TextField(
                controller: _controller,
                focusNode: data.focusNode,
                decoration: InputDecoration(
                  labelText: data.label,
                  hintText: data.hint,
                  suffixText: data.suffix,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onTap: _selectAndValidate,
                onChanged: data.onChanged,
              ),
              if (data.warning case final warning?) ...[
                const Gap(8),
                Text(
                  warning,
                  style: context.bullType.caption.copyWith(
                    color: context.bull.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
