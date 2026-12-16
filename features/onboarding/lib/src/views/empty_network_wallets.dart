import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:provisioning/provisioning.dart';

import '../onboarding_l10n.dart';
import '../presentation/network_wallet_setup_cubit.dart';
import '../presentation/network_wallet_setup_failure_l10n.dart';

/// The route supplies navigation; this view only presents setup state/actions.
class EmptyNetworkWallets extends StatelessWidget {
  final NetworkWalletProvisioning Function() provisioning;
  final Stream<bool> refreshing;
  final bool initiallyRefreshing;
  final VoidCallback onMainnet;
  final VoidCallback onImport;
  final VoidCallback onRecoverEncryptedVault;
  final VoidCallback onReady;

  const EmptyNetworkWallets({
    super.key,
    required this.provisioning,
    required this.refreshing,
    required this.initiallyRefreshing,
    required this.onMainnet,
    required this.onImport,
    required this.onRecoverEncryptedVault,
    required this.onReady,
  });

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => NetworkWalletSetupCubit(provisioning())
      ..reloadAfterRefresh(refreshing, initiallyRefreshing: initiallyRefreshing)
      ..load(),
    child: BlocConsumer<NetworkWalletSetupCubit, NetworkWalletSetupState>(
      listener: (context, state) {
        if (state.options?.network == NetworkEnv.mainnet) {
          onMainnet();
        } else if (state.completed) {
          onReady();
        }
      },
      builder: (context, state) {
        final options = state.options;
        // Mainnet retains its existing onboarding destination without
        // exposing the developer-only setup choices during the lookup.
        if (options?.network == NetworkEnv.mainnet ||
            (options == null && state.failure == null)) {
          return const SizedBox.shrink();
        }
        final cubit = context.read<NetworkWalletSetupCubit>();
        final enabled = !state.working;
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullFadingLinearProgress(trigger: state.working),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    BullSpacing.page,
                    BullSpacing.md,
                    BullSpacing.page,
                    BullSpacing.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (options != null) ...[
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _NetworkBadge(switch (options.network) {
                            NetworkEnv.mainnet => context.loc.electrumMainnet,
                            NetworkEnv.testnet => context.loc.electrumTestnet,
                            NetworkEnv.regtest => context.loc.electrumRegtest,
                            NetworkEnv.signet =>
                              context.loc.networkFeatureUnavailable,
                          }),
                        ),
                        const Gap(BullSpacing.sm),
                      ],
                      // Shown uppercase, announced in its original casing.
                      Semantics(
                        header: true,
                        label: context.loc.networkWalletSetupTitle,
                        child: ExcludeSemantics(
                          child: BullText(
                            context.loc.networkWalletSetupTitle.toUpperCase(),
                            style: context.bullType.pageTitle,
                          ),
                        ),
                      ),
                      if (options != null) ...[
                        const Gap(BullSpacing.xs),
                        BullText(
                          context.loc.networkWalletSetupDescription,
                          style: context.bullType.body,
                          color: context.bull.textMuted,
                        ),
                        if (!NetworkCapabilities.supports(
                          switch (options.network) {
                            NetworkEnv.mainnet => LiquidNetwork.mainnet,
                            NetworkEnv.testnet => LiquidNetwork.testnet,
                            NetworkEnv.regtest => LiquidNetwork.regtest,
                            NetworkEnv.signet => BitcoinNetwork.signet,
                          },
                          NetworkCapability.softwareWallet,
                        )) ...[
                          const Gap(BullSpacing.md),
                          BullNotice(
                            title: context.loc.receiveLiquid,
                            body: context.loc.networkFeatureUnavailable,
                          ),
                        ],
                        const Gap(BullSpacing.md),
                        BullListGroup(
                          children: [
                            BullListRow(
                              density: BullListRowDensity.tall,
                              leading: const BullIconBox(icon: Icons.add),
                              title: context.loc.networkWalletCreateAction,
                              enabled: enabled,
                              onTap: () => cubit.create(),
                            ),
                            BullListRow(
                              density: BullListRowDensity.tall,
                              leading: const BullIconBox(
                                icon: Icons.download_outlined,
                              ),
                              title: context.loc.networkWalletImportAction,
                              enabled: enabled,
                              onTap: onImport,
                            ),
                            // Kept on regtest, where vault recovery works today.
                            if (options.network == NetworkEnv.regtest)
                              BullListRow(
                                density: BullListRowDensity.tall,
                                leading: const BullIconBox(
                                  icon: Icons.lock_outline,
                                ),
                                title: context.loc.onboardingEncryptedVault,
                                enabled: enabled,
                                onTap: onRecoverEncryptedVault,
                              ),
                            // One row per secret that can be reused here.
                            for (final fingerprint in options.reusable)
                              BullListRow(
                                density: BullListRowDensity.tall,
                                leading: const BullIconBox(
                                  icon: Icons.key_outlined,
                                ),
                                title: context.loc.networkWalletReuseSecret,
                                subtitle:
                                    '${context.loc.walletDetailsWalletFingerprintLabel}: ${fingerprint.hex}',
                                enabled: enabled,
                                onTap: () => cubit.create(reuse: fingerprint),
                              ),
                          ],
                        ),
                      ],
                      if (state.failure case final failure?) ...[
                        const Gap(BullSpacing.md),
                        BullText(
                          failure.toTranslated(context),
                          style: context.bullType.body,
                        ),
                        if (options == null) ...[
                          const Gap(BullSpacing.md),
                          BullButton.primary(
                            label: context.loc.retry,
                            onPressed: cubit.load,
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The developer network this setup applies to, as a solid warning pill.
class _NetworkBadge extends StatelessWidget {
  const _NetworkBadge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    // The dark theme's warning is a light amber: ink keeps the label legible.
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.warning,
        borderRadius: BorderRadius.circular(context.bullShapes.badge),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: BullSpacing.xs,
          vertical: BullSpacing.xxs,
        ),
        child: Semantics(
          label: label,
          child: ExcludeSemantics(
            child: Text(
              label.toUpperCase(),
              style: context.bullType.eyebrow.copyWith(
                color: dark ? colors.background : colors.onPrimaryFixed,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
