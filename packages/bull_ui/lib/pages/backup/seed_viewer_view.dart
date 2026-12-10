import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The locked-down presentation shell. Any revealed content and its privacy
/// lifecycle are owned by the app and are not part of the preview.
class SeedViewerView extends StatelessWidget {
  const SeedViewerView({
    super.key,
    required this.title,
    this.loadingMessage,
    this.fetchError,
    this.emptyMessage,
    this.unreadable = false,
    this.revealLabel,
    this.onReveal,
    this.onBack,
    this.revealedContent,
  });

  final String title;
  final String? loadingMessage;
  final String? fetchError;
  final String? emptyMessage;
  final bool unreadable;
  final String? revealLabel;
  final VoidCallback? onReveal;
  final VoidCallback? onBack;
  final Widget? revealedContent;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: BullText(
        title,
        style: context.bullType.subtitle.copyWith(fontWeight: FontWeight.w700),
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: loadingMessage != null
            ? BullFadingLinearProgress(
                height: 3,
                trigger: true,
                backgroundColor: context.bull.surface,
                foregroundColor: context.bull.primary,
              )
            : const SizedBox(height: 3),
      ),
    ),
    body: _body(context),
  );

  Widget _body(BuildContext context) {
    if (loadingMessage case final message?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: BullText(
            message,
            style: context.bullType.body,
            color: context.bull.onSurface.withValues(alpha: 0.7),
            textAlign: .center,
          ),
        ),
      );
    }
    if (fetchError case final message?) {
      return Center(
        child: BullText(
          message,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          color: context.bull.error,
        ),
      );
    }
    if (emptyMessage case final message?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: BullText(
            message,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
            color: unreadable ? context.bull.error : context.bull.onSurface,
            textAlign: .center,
            maxLines: 3,
          ),
        ),
      );
    }
    if (revealedContent case final content?) return content;
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: Icon(
                Icons.visibility_off,
                size: 120,
                color: context.bull.onSurface.withValues(alpha: 0.3),
              ),
            ),
          ),
          if (revealLabel case final label?)
            Padding(
              padding: const EdgeInsets.all(24),
              child: BullButton.secondary(label: label, onPressed: onReveal),
            ),
        ],
      ),
    );
  }
}
