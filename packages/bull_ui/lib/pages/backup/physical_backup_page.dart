import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class PhysicalBackupPage extends StatelessWidget {
  const PhysicalBackupPage({
    super.key,
    required this.appBar,
    required this.body,
    this.verifying = false,
    this.nextLabel,
    this.onNext,
  });

  final PreferredSizeWidget appBar;
  final Widget body;
  final bool verifying;
  final String? nextLabel;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: verifying
        ? context.bull.onSecondary
        : context.bull.background,
    appBar: appBar,
    body: switch (nextLabel) {
      final label? => Column(
        children: [
          Expanded(child: SingleChildScrollView(child: body)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              children: [
                BullButton.primary(label: label, onPressed: onNext),
                Gap(MediaQuery.sizeOf(context).height * 0.05),
              ],
            ),
          ),
        ],
      ),
      null => body,
    },
  );

  /// Arranges the non-secret instructions around an app-owned sealed widget.
  static Widget instructions({
    required String heading,
    required String warning,
    String? lastTest,
    required Widget sealedContent,
    Widget? safetyNotice,
  }) => _PhysicalBackupInstructions(
    heading: heading,
    warning: warning,
    lastTest: lastTest,
    sealedContent: sealedContent,
    safetyNotice: safetyNotice,
  );
}

class _PhysicalBackupInstructions extends StatelessWidget {
  const _PhysicalBackupInstructions({
    required this.heading,
    required this.warning,
    required this.lastTest,
    required this.sealedContent,
    required this.safetyNotice,
  });

  final String heading;
  final String warning;
  final String? lastTest;
  final Widget sealedContent;
  final Widget? safetyNotice;

  @override
  Widget build(BuildContext context) {
    final captionStyle = context.bullType.caption.copyWith(
      fontWeight: .w700,
      color: context.bull.textMuted,
      letterSpacing: 0,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          BullText(
            heading,
            textAlign: .center,
            style: context.bullType.subtitle.copyWith(
              fontWeight: .w600,
              color: context.bull.text,
            ),
            maxLines: 2,
          ),
          const Gap(20),
          BullText(warning, textAlign: .center, style: captionStyle),
          if (lastTest case final message?)
            BullText(message, textAlign: .center, style: captionStyle),
          const Gap(32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: sealedContent,
          ),
          ?safetyNotice,
        ],
      ),
    );
  }
}
