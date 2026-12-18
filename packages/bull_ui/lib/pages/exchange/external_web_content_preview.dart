import 'package:bull_ui/bull_ui.dart';

/// An inert stand-in for a host-owned WebView in a page preview.
final class ExternalWebContentPreview extends StatelessWidget {
  final String message;

  const ExternalWebContentPreview({required this.message, super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(BullSpacing.lg),
      child: BullText(
        message,
        role: BullTextRole.body,
        textAlign: TextAlign.center,
      ),
    ),
  );
}
