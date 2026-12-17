import 'package:bull_ui/bull_ui.dart';

/// Notice shown when changing to the unsupported Liquid change-address tab.
class AddressChangeNotice extends StatelessWidget {
  const AddressChangeNotice({
    super.key,
    required this.title,
    required this.description,
    required this.okLabel,
  });

  final String title;
  final String description;
  final String okLabel;

  static Future<void> show(BuildContext context, {required Widget child}) =>
      BullBottomSheet.show<void>(context: context, child: child);

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Gap(24),
          Semantics(
            header: true,
            child: BullText(
              title,
              role: BullTextRole.subtitle,
              fontWeight: FontWeight.bold,
              textAlign: TextAlign.center,
            ),
          ),
          const Gap(8),
          Text(
            description,
            style: context.bullType.body.copyWith(
              color: context.bull.onSurface.withValues(alpha: 0.7),
            ),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const Gap(24),
          BullButton.secondary(
            label: okLabel,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    ),
  );
}
