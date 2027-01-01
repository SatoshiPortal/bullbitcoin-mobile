import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/entities/recoverbull_flow.dart';
import '../domain/recoverbull_server_url.dart';
import '../domain/usecases/manage_backup_settings_usecase.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';
import '../widgets/recoverbull_widgets.dart';
import 'connecting_view.dart';
import 'vault_key_instead.dart';
import 'vault_provider_selection_view.dart';

final recoverBullWebsite = Uri.parse('https://recoverbull.com/');

Future<void> openRecoverBullWebsite() async {
  if (await canLaunchUrl(recoverBullWebsite)) {
    await launchUrl(recoverBullWebsite, mode: LaunchMode.externalApplication);
  }
}

/// Asks for consent to reach the key server before any connection is made.
class ServerConfirmationView extends StatelessWidget {
  const ServerConfirmationView({super.key});

  Future<void> _accept(BuildContext context) async {
    final cubit = context.read<VaultFlowCubit>();
    final server = cubit.state.settings?.server;
    if (server == null) return;
    await cubit.settings(AcceptBackupServer(server));
    if (!context.mounted) return;
    if (cubit.state.settings?.permissionGranted != true) return;
    final next =
        RecoverBullFlowScope.of(context).flow == RecoverBullFlow.recoverVault
        ? const VaultProviderSelectionView()
        : const ConnectingView();
    await Navigator.of(context)
        .pushReplacement(MaterialPageRoute<void>(builder: (_) => next));
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VaultFlowCubit, VaultFlowState>(
      builder: (context, state) {
        final server =
            state.settings?.server.toString() ?? recoverBullDefaultServerUrl;
        final isDefault = state.settings?.isDefaultServer ?? true;
        return Scaffold(
          appBar: AppBar(
            leading: const RecoverBullBackButton(),
            title: BullText(
              context.loc.recoverbullServerConfirmTitle,
              style: context.bullType.subtitle.copyWith(
                fontWeight: FontWeight.w500,
              ),
              color: context.bull.onSurface,
            ),
          ),
          body: BullPinnedActions(
            actions: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: .stretch,
              children: [
                BullButton.primary(
                  label: context.loc.recoverbullContinue,
                  uppercase: true,
                  onPressed: (state.busy || state.settings == null)
                      ? null
                      : () => _accept(context),
                ),
                const Gap(8),
                const VaultKeyInsteadButton(),
                const Gap(8),
                Semantics(
                  button: true,
                  label: context.loc.recoverbullLearnMore,
                  onTap: openRecoverBullWebsite,
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    behavior: HitTestBehavior.opaque,
                    onTap: openRecoverBullWebsite,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: BullSizes.touchTarget,
                      ),
                      child: ExcludeSemantics(
                        child: Row(
                          mainAxisAlignment: .center,
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 20,
                              color: context.bull.primary,
                            ),
                            const Gap(8),
                            BullText(
                              context.loc.recoverbullLearnMore,
                              style: context.bullType.body,
                              color: context.bull.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  const Gap(24),
                  Icon(
                    isDefault ? Icons.verified_user : Icons.warning_amber,
                    size: 64,
                    color: isDefault
                        ? context.bull.primary
                        : context.bull.tertiary,
                  ),
                  const Gap(32),
                  BullText(
                    isDefault
                        ? context.loc.recoverbullServerUsingDefault
                        : context.loc.recoverbullServerUsingCustom,
                    style: context.bullType.subtitle.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: .center,
                  ),
                  const Gap(16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.bull.cardBackground,
                      borderRadius: BorderRadius.circular(
                        context.bullShapes.card,
                      ),
                      border: Border.all(color: context.bull.border),
                    ),
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        BullText(
                          context.loc.recoverbullServerUrlLabel,
                          style: context.bullType.caption.copyWith(
                            color: context.bull.textMuted,
                          ),
                        ),
                        const Gap(8),
                        BullText(
                          server,
                          style: context.bullType.body.copyWith(
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Gap(24),
                  if (!isDefault) ...[
                    BullNotice(
                      tone: BullNoticeTone.error,
                      tinted: true,
                      body: context.loc.recoverbullServerCustomWarning,
                    ),
                    const Gap(24),
                  ],
                  BullText(
                    context.loc.recoverbullServerTorNotice,
                    style: context.bullType.body.copyWith(
                      color: context.bull.textMuted,
                    ),
                    textAlign: .center,
                  ),
                  if (state.failure case final failure?) ...[
                    const Gap(16),
                    BullText(
                      failure.toTranslated(context),
                      style: context.bullType.body.copyWith(
                        color: context.bull.error,
                      ),
                      textAlign: .center,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
