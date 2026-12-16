import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/recoverbull_server_url.dart';
import '../domain/usecases/manage_backup_settings_usecase.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';
import 'connecting_view.dart';
import 'server_confirmation_view.dart';
import 'settings_view.dart';

/// The only page before the destination when a vault is first set up: what the
/// vault is, which key server it uses, and the consent to reach it over Tor.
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

  Future<void> _retry(BuildContext context) async {
    final cubit = context.read<VaultFlowCubit>();
    if (cubit.state.settings?.permissionGranted != true) {
      await _accept(context);
      return;
    }
    await cubit.connect(newRoute: true);
  }

  Future<void> _change(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const SettingsView()));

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
        final unreachable = state.keyServer == KeyServerStatus.offline;
        final failure = state.failure;
        return BullPageShell(
          title: loc.recoverbullVaultIntroTitle,
          onBack: () => recoverBullBack(context),
          footer: BullButton.primary(
            label: unreachable
                ? loc.recoverbullRetry
                : loc.recoverbullSetUpVault,
            uppercase: true,
            onPressed: state.busy || state.settings == null
                ? null
                : state.keyServer == KeyServerStatus.connecting
                ? null
                : () => unawaited(
                    unreachable ? _retry(context) : _accept(context),
                  ),
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Gap(BullSpacing.sm),
              _StatusDot(color: colors.warning, label: loc.recoverbullNotSetUp),
              const Gap(BullSpacing.sm),
              Text(
                loc.recoverbullVaultIntroDescription,
                style: context.bullType.label.copyWith(color: colors.textMuted),
              ),
              const Gap(BullSpacing.md),
              BullSectionHeader(
                title: loc.recoverbullKeyServerSection,
                actionLabel: loc.recoverbullKeyServerChange,
                onAction: () => unawaited(_change(context)),
              ),
              BullDetailsTable(
                items: [
                  BullDetailsTableItem(
                    label: isDefault
                        ? loc.recoverbullServerUsingDefault
                        : loc.recoverbullServerUsingCustom,
                    displayWidget: Icon(
                      isDefault ? Icons.check : Icons.warning_amber,
                      size: 18,
                      color: isDefault ? colors.success : colors.warning,
                    ),
                  ),
                  BullDetailsTableItem(
                    label: loc.recoverbullServerUrl,
                    displayValue: _shortOnion(server),
                  ),
                  if (unreachable)
                    BullDetailsTableItem(
                      label: loc.recoverbullKeyServerStatus,
                      displayWidget: Text(
                        loc.recoverbullUnreachable,
                        style: context.bullType.label.copyWith(
                          color: colors.primaryText,
                        ),
                      ),
                    ),
                ],
              ),
              const Gap(BullSpacing.md),
              if (!isDefault) ...[
                BullNotice(
                  tone: BullNoticeTone.warning,
                  body: loc.recoverbullServerCustomWarning,
                ),
                const Gap(BullSpacing.md),
              ],
              if (unreachable)
                BullNotice(
                  tone: BullNoticeTone.error,
                  title: loc.recoverbullKeyServerUnreachableTitle,
                  body: loc.recoverbullKeyServerUnreachableBody,
                )
              else if (failure != null)
                BullNotice(
                  tone: BullNoticeTone.error,
                  body: failure.toTranslated(context),
                )
              else
                BullNotice(
                  tone: BullNoticeTone.ink,
                  body: loc.recoverbullServerTorNotice,
                ),
              const Gap(BullSpacing.xs),
              Center(
                child: BullAdvancedOptionsLink(
                  label: loc.recoverbullLearnMore.toUpperCase(),
                  onPressed: () => unawaited(openRecoverBullWebsite()),
                  bold: true,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// `5m7enm…pmpyd.onion`: enough of the address to recognise it.
String _shortOnion(String server) {
  final host = Uri.tryParse(server)?.host ?? server;
  const tail = 11;
  if (host.length <= 6 + 1 + tail) return host;
  return '${host.substring(0, 6)}…${host.substring(host.length - tail)}';
}

class _StatusDot extends StatelessWidget {
  final Color color;
  final String label;

  const _StatusDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const Gap(BullSpacing.sm),
          Text(
            label,
            style: context.bullType.label.copyWith(
              fontWeight: FontWeight.w600,
              color: context.bull.text,
            ),
          ),
        ],
      ),
    );
  }
}
