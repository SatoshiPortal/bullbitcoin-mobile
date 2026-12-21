import 'package:bull_ui/bull_ui.dart';

final class ArkClaimRecoveryData {
  final List<Widget> rows;
  final bool loading;
  final String? failure;
  final String? outcome;

  const ArkClaimRecoveryData({
    required this.rows,
    required this.loading,
    required this.failure,
    required this.outcome,
  });
}

final class ArkClaimRecoveryCopy {
  final String signedClaimRecovery;
  final String reannounceSignedClaim;
  final String refresh;
  final String loadingLabel;

  const ArkClaimRecoveryCopy({
    required this.signedClaimRecovery,
    required this.reannounceSignedClaim,
    required this.refresh,
    required this.loadingLabel,
  });
}

class ArkClaimRecoveryPage extends StatelessWidget {
  final ArkClaimRecoveryData data;
  final ArkClaimRecoveryCopy copy;
  final Widget? hero;
  final VoidCallback onBack;
  final VoidCallback onRefresh;
  final VoidCallback? onConfirm;

  const ArkClaimRecoveryPage({
    super.key,
    required this.data,
    required this.copy,
    this.hero,
    required this.onBack,
    required this.onRefresh,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final showSkeleton = data.loading && data.rows.isEmpty;
    final refresh = data.failure != null || data.outcome != null;
    final confirm = onConfirm;
    final refreshAction = BullStackAction(
      label: copy.refresh,
      onPressed: onRefresh,
    );
    return BullPageShell(
      title: copy.signedClaimRecovery,
      onBack: onBack,
      scrollable: !showSkeleton,
      body: showSkeleton
          ? BullDetailsSkeleton(loadingLabel: copy.loadingLabel, actionCount: 1)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hero case final amount?) ...[
                  amount,
                  const Gap(BullSpacing.lg),
                ],
                if (data.rows.isNotEmpty)
                  BullDetailsTable(framed: false, items: data.rows),
                if (data.failure case final failure?)
                  BullNotice(
                    body: failure,
                    tone: BullNoticeTone.error,
                    tinted: true,
                  ),
                if (data.outcome case final outcome?)
                  BullText(
                    outcome,
                    role: BullTextRole.body,
                    textAlign: TextAlign.center,
                  ),
              ],
            ),
      footer: (data.loading && !showSkeleton) || confirm != null || refresh
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (data.loading && !showSkeleton) ...[
                  Semantics(
                    label: copy.loadingLabel,
                    liveRegion: true,
                    child: const Center(child: BullLoader.small()),
                  ),
                  const Gap(BullSpacing.sm),
                ],
                if (confirm != null)
                  BullActionStack(
                    primary: BullStackAction(
                      label: copy.reannounceSignedClaim,
                      onPressed: data.loading ? null : confirm,
                    ),
                    secondary: [if (refresh) refreshAction],
                  )
                else if (refresh)
                  BullActionStack(primary: refreshAction),
              ],
            )
          : null,
    );
  }
}
