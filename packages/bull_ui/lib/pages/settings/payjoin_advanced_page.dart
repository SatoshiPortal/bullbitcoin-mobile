import 'package:bull_ui/app_theme.dart';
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: widget.onBack == null
          ? null
          : BackButton(onPressed: widget.onBack),
      title: Text(widget.title),
    ),
    body: SafeArea(
      child: BullKeyboardActions(
        doneText: widget.doneLabel,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _threshold(
                  context,
                  widget.minimum,
                  controller: _minimumController,
                  focusNode: _minimumNode,
                ),
                const Gap(24),
                _threshold(
                  context,
                  widget.expiry,
                  controller: _expiryController,
                  focusNode: _expiryNode,
                ),
                const Gap(24),
                BullText(
                  widget.serversTitle,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Gap(8),
                for (final server in widget.servers)
                  BullText(server, style: context.bullType.body),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _threshold(
    BuildContext context,
    PayjoinThreshold data, {
    required TextEditingController controller,
    required FocusNode focusNode,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The input carries the title as its accessible name.
                ExcludeSemantics(
                  child: BullText(
                    data.title,
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const Gap(4),
                BullText(
                  data.description,
                  style: context.bullType.caption.copyWith(
                    color: context.appColors.onSurfaceVariant,
                  ),
                  maxLines: 4,
                ),
              ],
            ),
          ),
          const Gap(16),
          SizedBox(
            width: 140,
            child: BullInputText(
              value: data.value,
              controller: controller,
              focusNode: focusNode,
              semanticLabel: data.title,
              digitsOnly: true,
              suffixText: data.suffix,
              onChanged: data.onChanged,
            ),
          ),
        ],
      ),
      if (data.error case final error?) ...[
        const Gap(4),
        BullText(
          error,
          style: context.bullType.label
              .copyWith(fontWeight: FontWeight.w400)
              .copyWith(color: context.appColors.error),
        ),
      ],
    ],
  );
}
