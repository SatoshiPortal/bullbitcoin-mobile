import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef PayjoinThreshold = ({
  String title,
  String description,
  String? error,
  Widget field,
});

class PayjoinAdvancedPage extends StatelessWidget {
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: Text(title),
    ),
    body: SafeArea(
      child: BullKeyboardActions(
        doneText: doneLabel,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _threshold(context, minimum),
                const Gap(24),
                _threshold(context, expiry),
                const Gap(24),
                BullText(
                  serversTitle,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Gap(8),
                for (final server in servers)
                  BullText(server, style: context.bullType.body),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _threshold(BuildContext context, PayjoinThreshold data) => Column(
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
          SizedBox(width: 140, child: data.field),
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
