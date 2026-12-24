import '../generated/l10n/fees_localizations.dart' show FeesLocalizations;

import 'package:bull_ui/bull_ui.dart';

/// The Bitcoin fee estimate sources the page offers.
enum FeeSourceOption {
  mempool,
  electrum;

  String _label(FeesLocalizations loc) => switch (this) {
    mempool => loc.feeSourceMempool,
    electrum => loc.feeSourceElectrum,
  };

  String _description(FeesLocalizations loc) => switch (this) {
    mempool => loc.feeSourceMempoolDescription,
    electrum => loc.feeSourceElectrumDescription,
  };
}

typedef FeeSourceOptionData = ({
  FeeSourceOption option,
  bool selected,
  VoidCallback? onTap,
});

typedef FeeSourceFailureData = ({String message, VoidCallback onRetry});

/// Chooses where the suggested Bitcoin network fees come from: a muted intro
/// line, then a hairline single-select list with a check on the source in use.
class FeeSourcePage extends StatelessWidget {
  const FeeSourcePage({
    super.key,
    required this.onBack,
    required this.busy,
    required this.options,
    required this.failure,
  });

  final VoidCallback onBack;
  final bool busy;
  final List<FeeSourceOptionData> options;

  /// The translated message of the failure the app is showing, if any.
  final FeeSourceFailureData? failure;

  @override
  Widget build(BuildContext context) {
    final loc = FeesLocalizations.of(context);
    return BullPageShell(
      title: loc.feeSourceTitle,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: busy),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullText(
            loc.feeSourceCaption,
            role: BullTextRole.body,
            color: context.bull.textMuted,
          ),
          const Gap(BullSpacing.md),
          BullListGroup(
            children: [for (final data in options) _row(context, loc, data)],
          ),
          if (failure case final data?) ...[
            const Gap(BullSpacing.md),
            BullErrorState(
              message: data.message,
              retryLabel: loc.feeSourceRetry,
              onRetry: data.onRetry,
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    FeesLocalizations loc,
    FeeSourceOptionData data,
  ) {
    final (:option, :selected, :onTap) = data;
    final label = option._label(loc);
    final description = option._description(loc);
    final colors = context.bull;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: label,
      hint: description,
      button: true,
      enabled: onTap != null,
      focusable: onTap != null,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      onTap: onTap,
      child: BullListRow(
        title: label,
        subtitle: description,
        density: BullListRowDensity.tall,
        onTap: onTap,
        showChevron: false,
        trailing: selected
            ? BullGlyph(BullGlyphShape.check, size: 18, color: colors.text)
            : null,
      ),
    );
  }
}
