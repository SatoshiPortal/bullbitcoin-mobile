import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionDetailsViewRow;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/recoverbull_server_url.dart';
import '../domain/usecases/manage_backup_settings_usecase.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';
import '../widgets/key_server_url_sheet.dart';
import 'connecting_view.dart';
import 'server_confirmation_view.dart';

/// The only page before the destination when a vault is first set up: what the
/// vault is, which key server it uses, and the consent to reach it.
///
/// It is shown once; after consent the flow goes straight to the connection.
class VaultSetupIntroView extends StatelessWidget {
  const VaultSetupIntroView({super.key});

  Future<void> _accept(BuildContext context) async {
    final cubit = context.read<VaultFlowCubit>();
    final server = cubit.state.settings?.server;
    if (server == null) return;
    await cubit.settings(AcceptBackupServer(server));
    if (!context.mounted) return;
    if (cubit.state.settings?.permissionGranted != true) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const ConnectingView()),
    );
  }

  Future<void> _change(BuildContext context) => KeyServerUrlSheet.show(context);

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    return BlocConsumer<VaultFlowCubit, VaultFlowState>(
      listenWhen: (before, after) =>
          before.keyServer != KeyServerStatus.online &&
          after.keyServer == KeyServerStatus.online,
      listener: (context, state) => unawaited(
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const ConnectingView()),
        ),
      ),
      builder: (context, state) {
        final colors = context.bull;
        final server =
            state.settings?.server.toString() ?? recoverBullDefaultServerUrl;
        final isDefault = server == recoverBullDefaultServerUrl;
        final canEdit = state.settings?.serverEditable ?? false;
        final failure = state.failure;
        final scope = RecoverBullFlowScope.of(context);
        return BullPageShell(
          title: loc.recoverbullVaultIntroTitle,
          onBack: () => recoverBullBack(context),
          footer: BullButton.primary(
            label: loc.recoverbullSetUpVault,
            uppercase: true,
            onPressed: state.busy || state.settings == null
                ? null
                : state.keyServer == KeyServerStatus.connecting
                ? null
                : () => unawaited(_accept(context)),
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Gap(BullSpacing.sm),
              Semantics(
                header: true,
                label: loc.recoverbullNotSetUp,
                excludeSemantics: true,
                child: Text(
                  loc.recoverbullNotSetUp.toUpperCase(),
                  style: context.bullType.pageTitle.copyWith(
                    color: colors.text,
                  ),
                ),
              ),
              const Gap(BullSpacing.xs),
              Text(
                loc.recoverbullVaultIntroDescription,
                style: context.bullType.body.copyWith(color: colors.textMuted),
              ),
              const Gap(BullSpacing.xs),
              BullSectionHeader(
                title: loc.recoverbullKeyServerSection,
                actionLabel: canEdit ? loc.recoverbullKeyServerChange : null,
                onAction: canEdit ? () => unawaited(_change(context)) : null,
              ),
              TransactionDetailsViewRow(
                label: loc.recoverbullServerStep,
                value: Text(
                  isDefault
                      ? loc.recoverbullServerDefaultValue
                      : loc.recoverbullServerCustomValue,
                  textAlign: TextAlign.end,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TransactionDetailsViewRow(
                label: loc.recoverbullServerUrlRow,
                value: BullTextLink(
                  text: _shortHost(server),
                  textAlign: TextAlign.end,
                  semanticsLabel:
                      '${loc.recoverbullServerUrlRow}: ${_shortHost(server)}',
                  copyValue: server,
                  copiedMessage: scope.copiedMessage,
                  onLongPressHint: MaterialLocalizations.of(context)
                      .copyButtonLabel,
                  onTap: () => unawaited(
                    BullIdentifierSheet.show(
                      context,
                      title: loc.recoverbullServerUrl,
                      value: server,
                      copyLabel: MaterialLocalizations.of(context)
                          .copyButtonLabel,
                      copiedMessage: scope.copiedMessage,
                    ),
                  ),
                ),
              ),
              const Gap(BullSpacing.sm),
              if (!isDefault) ...[
                BullNotice(
                  tone: BullNoticeTone.warning,
                  body: loc.recoverbullServerCustomWarning,
                ),
                const Gap(BullSpacing.sm),
              ],
              if (failure != null) ...[
                BullNotice(
                  tone: BullNoticeTone.error,
                  body: failure.toTranslated(context),
                ),
                const Gap(BullSpacing.sm),
              ],
              BullTextLink(
                text: loc.recoverbullLearnMore,
                textAlign: TextAlign.start,
                onTap: () => unawaited(openRecoverBullWebsite()),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The host shortened to its ends: enough to recognise the server.
String _shortHost(String server) =>
    bullShortIdentifier(Uri.tryParse(server)?.host ?? server);
