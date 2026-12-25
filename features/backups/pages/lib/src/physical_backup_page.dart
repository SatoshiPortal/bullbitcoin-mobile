import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/backups_localizations.dart';

class PhysicalBackupPage extends StatelessWidget {
  const PhysicalBackupPage({
    super.key,
    required this.appBar,
    required this.body,
    this.showNext = false,
    this.onNext,
  });

  final PreferredSizeWidget appBar;
  final Widget body;
  final bool showNext;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.bull.background,
    appBar: appBar,
    body: switch (showNext
        ? BackupsLocalizations.of(context).testBackupNext
        : null) {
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

  /// Arranges the challenge prompt around an app-owned sealed widget.
  static Widget instructions({
    required String heading,
    required String warning,
    String? lastTest,
    required Widget sealedContent,
    Widget? safetyNotice,
  }) => _PhysicalBackupInstructionsLayout(
    heading: heading,
    warning: warning,
    lastTest: lastTest,
    sealedContent: sealedContent,
    safetyNotice: safetyNotice,
  );
}

/// The localized write-down instructions surround an opaque, caller-owned slot.
class PhysicalBackupInstructions extends StatelessWidget {
  const PhysicalBackupInstructions({
    super.key,
    this.lastTestTimestamp,
    required this.sealedContent,
    this.safetyNotice,
  });

  final String? lastTestTimestamp;
  final Widget sealedContent;
  final Widget? safetyNotice;

  @override
  Widget build(BuildContext context) {
    final copy = BackupsLocalizations.of(context);
    final timestamp = lastTestTimestamp;
    return _PhysicalBackupInstructionsLayout(
      heading: copy.testBackupWriteDownPhrase,
      warning: copy.testBackupStoreItSafe,
      lastTest: timestamp == null
          ? null
          : copy.testBackupLastBackupTest(timestamp),
      sealedContent: sealedContent,
      safetyNotice: safetyNotice,
    );
  }
}

class _PhysicalBackupInstructionsLayout extends StatelessWidget {
  const _PhysicalBackupInstructionsLayout({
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

/// The app composes any wallet selection action outside this toolbar.
class PhysicalBackupBar extends StatelessWidget implements PreferredSizeWidget {
  const PhysicalBackupBar({
    super.key,
    this.walletName,
    this.onBack,
    this.walletPicker,
  });

  final String? walletName;
  final VoidCallback? onBack;
  final Widget? walletPicker;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final copy = BackupsLocalizations.of(context);
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: onBack,
      ),
      title: Text(
        copy.testBackupWalletTitle(
          walletName ?? copy.globalDefaultBitcoinWalletLabel,
        ),
      ),
      actions: [?walletPicker],
    );
  }
}
