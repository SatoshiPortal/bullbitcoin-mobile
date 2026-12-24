import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef PayjoinThreshold = ({
  String title,
  String description,
  String value,
  String suffix,
  String? error,
  ValueChanged<String> onChanged,
});

class PayjoinAdvancedPage extends StatefulWidget {
  final String title;
  final String doneLabel;
  final PayjoinThreshold minimum;
  final PayjoinThreshold expiry;
  final String serversTitle;
  final List<String> servers;
  final VoidCallback? onBack;

  const PayjoinAdvancedPage({
    super.key,
    required this.title,
    required this.doneLabel,
    required this.minimum,
    required this.expiry,
    required this.serversTitle,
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
    _minimumController = TextEditingController(text: widget.minimum.value);
    _expiryController = TextEditingController(text: widget.expiry.value);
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
  Widget build(BuildContext context) => BullPageShell(
    title: widget.title,
    onBack: widget.onBack,
    scrollable: false,
    body: BullKeyboardActions(
      doneText: widget.doneLabel,
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullListGroup(
              children: [
                _threshold(
                  context,
                  widget.minimum,
                  controller: _minimumController,
                  focusNode: _minimumNode,
                ),
                _threshold(
                  context,
                  widget.expiry,
                  controller: _expiryController,
                  focusNode: _expiryNode,
                ),
              ],
            ),
            BullSectionHeader(title: widget.serversTitle),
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

  /// Prototype `.list.mono > .li.compact`: a read-only host per row.
  Widget _server(BuildContext context, String server) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: BullSizes.rowCompact),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: Text(
          server,
          style: context.bullType.identifierCompact.copyWith(
            color: context.bull.text,
          ),
        ),
      ),
    ),
  );

  /// Prototype `.li`: title and caption on the left, a compact unit field on
  /// the right, the caller's range error under the caption.
  Widget _threshold(
    BuildContext context,
    PayjoinThreshold data, {
    required TextEditingController controller,
    required FocusNode focusNode,
  }) {
    final colors = context.bull;
    final typography = context.bullType;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.row),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The input carries the title as its accessible name.
                  ExcludeSemantics(
                    child: Text(
                      data.title,
                      style: typography.body.copyWith(
                        color: colors.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Gap(2),
                  Text(
                    data.description,
                    style: typography.caption.copyWith(color: colors.textMuted),
                  ),
                  if (data.error case final error?) ...[
                    const Gap(BullSpacing.xxs),
                    Text(
                      error,
                      style: typography.caption.copyWith(color: colors.error),
                    ),
                  ],
                ],
              ),
            ),
            const Gap(BullSpacing.md),
            SizedBox(
              width: BullSizes.inlineField,
              child: BullInputText(
                value: data.value,
                controller: controller,
                focusNode: focusNode,
                semanticLabel: data.title,
                digitsOnly: true,
                suffixText: data.suffix,
                suffixStyle: typography.caption.copyWith(
                  color: colors.textMuted,
                ),
                onChanged: data.onChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
