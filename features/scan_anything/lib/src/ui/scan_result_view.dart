import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullSettingsEntryItem,
        BullSnackBar,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/entities/scan_action.dart';
import '../domain/entities/scanned_content.dart';
import '../presentation/scan_anything_cubit.dart';
import '../presentation/scan_anything_failure_l10n.dart';
import '../presentation/scan_anything_l10n.dart';
import '../presentation/scanned_content_l10n.dart';
import '../scan_action_handlers.dart';

class ScanResultView extends StatelessWidget {
  final ScanActionHandlers actions;

  const ScanResultView({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    final content = context.select(
      (ScanAnythingCubit cubit) => switch (cubit.state) {
        ScanIdentified(:final content) => content,
        _ => null,
      },
    );
    if (content == null) return const SizedBox.shrink();
    return MultiBlocListener(
      listeners: [
        BlocListener<ScanAnythingCubit, ScanAnythingState>(
          listenWhen: (previous, current) =>
              current is ScanIdentified &&
              current.actionFailure != null &&
              previous != current,
          listener: (context, state) {
            if (state case ScanIdentified(actionFailure: final failure?)) {
              BullSnackBar.show(
                context,
                message: failure.toTranslated(context),
              );
            }
          },
        ),
        BlocListener<ScanAnythingCubit, ScanAnythingState>(
          listenWhen: (_, current) =>
              current is ScanIdentified && current.link != null,
          listener: (context, state) async {
            if (state case ScanIdentified(link: final link?)) {
              context.read<ScanAnythingCubit>().linkOpened();
              await launchUrl(link, mode: LaunchMode.externalApplication);
            }
          },
        ),
      ],
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              children: [
                _Header(content: content),
                const Gap(16),
                ..._details(context, content),
                if (content.actions.isNotEmpty) ...[
                  const Gap(24),
                  Semantics(
                    header: true,
                    child: Text(
                      context.scanLoc.scanActionsTitle,
                      style: context.bullType.title,
                    ),
                  ),
                  const Gap(8),
                  for (final action in content.actions)
                    BullSettingsEntryItem(
                      icon: action.icon,
                      title: action.label(context),
                      contentPadding: EdgeInsets.zero,
                      onTap: () => _run(context, action),
                    ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: BullButton.primary(
              label: context.scanLoc.scanAgain,
              onPressed: context.read<ScanAnythingCubit>().reset,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _details(BuildContext context, ScannedContent content) {
    final loc = context.scanLoc;
    return switch (content) {
      BitcoinAddressContent(:final address, :final network) => [
        _Row(loc.scanContent, address),
        _Row(loc.scanNetwork, network.env.label(context)),
      ],
      LiquidAddressContent(:final address, :final network) => [
        _Row(loc.scanContent, address),
        _Row(loc.scanNetwork, network.env.label(context)),
      ],
      Bip21Content() => [
        _Row(loc.scanContent, content.address),
        _Row(loc.scanNetwork, content.network.env.label(context)),
        if (content.amountSat case final amount?)
          _Row(loc.scanAmount, loc.scanAmountSats(amount)),
        if (content.label.isNotEmpty) _Row(loc.scanLabel, content.label),
        if (content.hasLightning) _Note(loc.scanIncludesLightning),
        if (content.hasPayjoin) _Note(loc.scanIncludesPayjoin),
      ],
      LightningInvoiceContent() => [
        _Row(loc.scanContent, content.invoice),
        _Row(loc.scanAmount, loc.scanAmountSats(content.amountSat)),
        if (content.description.isNotEmpty)
          _Row(loc.scanDescription, content.description),
        if (content.expiresAt case final expiresAt?)
          _Row(
            loc.scanExpires,
            MaterialLocalizations.of(context).formatMediumDate(expiresAt),
          ),
        if (content.isExpired) _Note(loc.scanInvoiceExpired),
      ],
      LightningAddressContent(:final address) => [
        _Row(loc.scanContent, address),
      ],
      SilentPaymentAddressContent(
        :final address,
        :final network,
        :final canSend,
      ) =>
        [
          _Row(loc.scanContent, address),
          _Row(loc.scanNetwork, network.env.label(context)),
          if (!canSend) _Note(loc.scanSilentPaymentNotSetUp),
        ],
      WatchOnlyContent(:final input, :final existingWallet) => [
        _Row(loc.scanContent, input.pubkey),
        _Row(loc.scanNetwork, input.keyNetwork.env.label(context)),
        if (existingWallet != null) _Note(loc.scanAlreadyImported),
      ],
      WalletExportContent(:final export) => [
        _Row(
          loc.scanScriptTypes,
          export.scripts.map((script) => script.label).join(', '),
        ),
      ],
      PsbtContent(:final psbt) => [_Row(loc.scanContent, psbt)],
      SignedTransactionContent(:final hex) => [_Row(loc.scanContent, hex)],
      TransactionIdContent(:final txid) => [_Row(loc.scanContent, txid)],
      ElectrumServerContent(:final address, :final useSsl) => [
        _Row(loc.scanContent, address),
        _Row(
          loc.scanConnection,
          useSsl ? loc.scanConnectionSsl : loc.scanConnectionTcp,
        ),
      ],
      WrongNetworkContent(:final detected, :final active) => [
        if (detected.text case final text?) _Row(loc.scanContent, text),
        _Warning(
          loc.scanWrongNetwork(
            detected.networkEnv?.label(context) ?? '',
            active.label(context),
          ),
        ),
      ],
      RecoveryPhraseContent() => [_Warning(loc.scanRecoveryPhraseWarning)],
      PrivateKeyContent() => [_Warning(loc.scanPrivateKeyWarning)],
    };
  }

  Future<void> _run(BuildContext context, ScanAction action) async {
    switch (action) {
      case SendAction(:final request, :final silentPayment):
        await actions.send(context, request, silentPayment: silentPayment);
      case SwapToAddressAction(:final address, :final network):
        await actions.swapToAddress(context, address, network);
      case OpenInExplorerAction(:final page):
        await context.read<ScanAnythingCubit>().openInExplorer(page);
      case ReviewAndBroadcastAction(:final payload):
        await actions.reviewAndBroadcast(context, payload);
      case ImportWatchOnlyAction(:final input):
        await actions.importWatchOnly(context, input);
      case ImportWatchOnlyExportAction(:final export):
        await actions.importWatchOnlyExport(context, export);
      case OpenWalletAction(:final wallet):
        await actions.openWallet(context, wallet.id);
      case AddElectrumServerAction(:final server):
        await actions.addElectrumServer(context, server);
      case CopyAction(:final text):
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) {
          BullSnackBar.show(context, message: context.scanLoc.scanCopied);
        }
    }
  }
}

class _Header extends StatelessWidget {
  final ScannedContent content;

  const _Header({required this.content});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Row(
        children: [
          Icon(content.icon, size: 32, color: context.bull.primary),
          const Gap(12),
          Expanded(
            child: Text(
              content.typeName(context),
              style: context.bullType.headline,
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;

  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          const Gap(12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: context.bullType.body,
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;

  const _Note(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        text,
        style: context.bullType.caption.copyWith(color: context.bull.textMuted),
      ),
    );
  }
}

class _Warning extends StatelessWidget {
  final String text;

  const _Warning(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_outlined, color: context.bull.error),
          const Gap(12),
          Expanded(
            child: Text(
              text,
              style: context.bullType.body.copyWith(color: context.bull.error),
            ),
          ),
        ],
      ),
    );
  }
}
