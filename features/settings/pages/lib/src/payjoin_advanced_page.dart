import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/settings_localizations.dart';

typedef _PayjoinThreshold = ({
  String title,
  String description,
  String suffix,
  String? error,
  ValueChanged<String> onChanged,
});

typedef PayjoinThresholdInput = ({
  int initial,
  int min,
  int max,
  ValueChanged<int?> onValue,
});

class PayjoinAdvancedPage extends StatefulWidget {
  final PayjoinThresholdInput minimumInput;
  final PayjoinThresholdInput expiryInput;
  final List<String> servers;
  final VoidCallback? onBack;

  const PayjoinAdvancedPage({
    super.key,
    required this.minimumInput,
    required this.expiryInput,
    required this.servers,
    this.onBack,
  });

  @override
  State<PayjoinAdvancedPage> createState() => _PayjoinAdvancedPageState();
}

class _PayjoinAdvancedPageState extends State<PayjoinAdvancedPage> {
  late final TextEditingController _minimumController;
  late final TextEditingController _expiryController;
  final FocusNode _minimumNode = FocusNode();
  final FocusNode _expiryNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _minimumController = TextEditingController(
      text: widget.minimumInput.initial.toString(),
    );
    _expiryController = TextEditingController(
      text: widget.expiryInput.initial.toString(),
    );
  }

  @override
  void dispose() {
    _minimumController.dispose();
    _expiryController.dispose();
    _minimumNode.dispose();
    _expiryNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = SettingsLocalizations.of(context);
    final minimum = _localizedThreshold(
      widget.minimumInput,
      _minimumController,
      title: copy.settingsPayjoinMinAmountTitle,
      description: copy.settingsPayjoinMinAmountDescription,
      suffix: copy.settingsPayjoinSatsUnit,
      rangeError: copy.settingsPayjoinMinAmountRangeError,
    );
    final expiry = _localizedThreshold(
      widget.expiryInput,
      _expiryController,
      title: copy.settingsPayjoinExpireTitle,
      description: copy.settingsPayjoinExpireMinutesDescription,
      suffix: copy.settingsPayjoinMinutesUnit,
      rangeError: copy.settingsPayjoinExpireMinutesRangeError,
    );
    return BullPageShell(
      title: copy.settingsPayjoinAdvancedTitle,
      onBack: widget.onBack,
      scrollable: false,
      body: BullKeyboardActions(
        doneText: copy.doneButton,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullListGroup(
                children: [
                  _threshold(
                    context,
                    minimum,
                    controller: _minimumController,
                    focusNode: _minimumNode,
                  ),
                  _threshold(
                    context,
                    expiry,
                    controller: _expiryController,
                    focusNode: _expiryNode,
                  ),
                ],
              ),
              BullSectionHeader(title: copy.settingsPayjoinServersTitle),
              BullListGroup(
                children: [
                  for (final server in widget.servers) _server(context, server),
                ],
              ),
              const Gap(BullSpacing.lg),
            ],
          ),
        ),
      ),
    );
  }

  _PayjoinThreshold _localizedThreshold(
    PayjoinThresholdInput input,
    TextEditingController controller, {
    required String title,
    required String description,
    required String suffix,
    required String Function(int, int) rangeError,
  }) {
    int? accepted(String value) {
      final number = int.tryParse(value);
      return number != null && number >= input.min && number <= input.max
          ? number
          : null;
    }

    final value = controller.text;
    return (
      title: title,
      description: description,
      suffix: suffix,
      error: value.isNotEmpty && accepted(value) == null
          ? rangeError(input.min, input.max)
          : null,
      onChanged: (value) {
        setState(() {});
        input.onValue(accepted(value));
      },
    );
  }

  /// A public server host opens its full value and copy action.
  Widget _server(BuildContext context, String server) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: BullSizes.rowCompact),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: BullValueLink(
          value: server,
          semanticsLabel: SettingsLocalizations.of(context)
              .settingsPayjoinServersTitle,
          copyLabel: BullUiLocalizations.of(context).copyDialogButton,
          copiedMessage: BullUiLocalizations.of(context).copiedToClipboard,
        ),
      ),
    ),
  );

  /// An editable threshold with its explanation below the field.
  Widget _threshold(
    BuildContext context,
    _PayjoinThreshold data, {
    required TextEditingController controller,
    required FocusNode focusNode,
  }) {
    final colors = context.bull;
    final typography = context.bullType;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.row),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullInputText(
              value: controller.text,
              controller: controller,
              focusNode: focusNode,
              label: data.title,
              semanticLabel: data.title,
              digitsOnly: true,
              suffixText: data.suffix,
              suffixStyle: typography.body.copyWith(color: colors.textMuted),
              error: data.error,
              onChanged: data.onChanged,
            ),
            const Gap(BullSpacing.xxs),
            Text(
              data.description,
              style: typography.caption.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
