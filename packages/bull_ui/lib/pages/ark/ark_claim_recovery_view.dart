import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages/ark/ark_information_view.dart'
    show ArkInformationRowData;

final class ArkClaimRecoveryData {
  final List<ArkInformationRowData> rows;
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
  final String copied;

  const ArkClaimRecoveryCopy({
    required this.signedClaimRecovery,
    required this.reannounceSignedClaim,
    required this.refresh,
    required this.copied,
  });
}

class ArkClaimRecoveryView extends StatelessWidget {
  final ArkClaimRecoveryData data;
  final ArkClaimRecoveryCopy copy;
  final VoidCallback onBack;
  final VoidCallback onRefresh;
  final VoidCallback? onConfirm;

  const ArkClaimRecoveryView({
    super.key,
    required this.data,
    required this.copy,
    required this.onBack,
    required this.onRefresh,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.md,
            BullSpacing.zero,
            BullSpacing.md,
            BullSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullTopBar(
                title: copy.signedClaimRecovery,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(
                    copy.signedClaimRecovery,
                    role: BullTextRole.title,
                  ),
                ),
                onBack: onBack,
              ),
              const Gap(BullSpacing.md),
              if (data.rows.isNotEmpty) ...[
                BullDetailsTable(
                  items: [
                    for (final row in data.rows)
                      BullDetailsTableItem(
                        label: row.label,
                        displayValue: row.displayValue,
                        copyValue: row.copyValue,
                        copiedMessage: copy.copied,
                      ),
                  ],
                ),
                const Gap(BullSpacing.md),
              ],
              if (data.loading) ...[
                const Center(child: BullLoader.large()),
                const Gap(BullSpacing.sm),
              ],
              if (onConfirm != null)
                BullButton.big(
                  label: copy.reannounceSignedClaim,
                  disabled: data.loading,
                  onPressed: onConfirm ?? () {},
                  bgColor: context.bull.primary,
                  textColor: context.bull.onPrimary,
                ),
              if (data.failure case final failure?) ...[
                // Refused: why, in red, as the app shows it.
                BullText(
                  failure,
                  role: BullTextRole.body,
                  fontWeight: FontWeight.w500,
                  color: context.bull.error,
                  textAlign: TextAlign.center,
                  maxLines: 5,
                ),
                const Gap(BullSpacing.sm),
                BullButton.big(
                  label: copy.refresh,
                  onPressed: onRefresh,
                  bgColor: context.bull.surface,
                  textColor: context.bull.text,
                  outlined: true,
                ),
              ],
              if (data.outcome case final outcome?) ...[
                BullText(
                  outcome,
                  role: BullTextRole.body,
                  textAlign: TextAlign.center,
                  maxLines: 5,
                ),
                const Gap(BullSpacing.sm),
                BullButton.big(
                  label: copy.refresh,
                  onPressed: onRefresh,
                  bgColor: context.bull.surface,
                  textColor: context.bull.text,
                  outlined: true,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
