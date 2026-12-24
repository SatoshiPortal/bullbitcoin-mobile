import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show
        ArkInformationCopy,
        ArkInformationData,
        ArkInformationPage,
        ArkInformationRowData,
        ArkInformationSectionData;
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';

import '../presentation/ark_l10n.dart';
import '../ark_amount.dart';

/// Roughly one bitcoin block every ten minutes.
const _blocksPerDay = 144;

class ArkInformationView extends StatelessWidget {
  final ArkSnapshot snapshot;
  final ArkAccountConfig config;

  const ArkInformationView({
    super.key,
    required this.snapshot,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final info = snapshot.serverInfo;
    String sats(Sats? amount) =>
        amount == null ? l10n.unknown : formatArkSats(context, amount);
    String blocks(int? count) {
      if (count == null) return l10n.unknown;
      final days = (count / _blocksPerDay).round();
      if (days < 1) return l10n.infoBlocks(count);
      return l10n.infoBlocksDays(_grouped(context, count), days);
    }

    String seconds(int? value) {
      if (value == null) return l10n.unknown;
      if (value < 60 || value % 60 != 0) {
        return l10n.infoSeconds(_grouped(context, value));
      }
      return l10n.infoSecondsMinutes(
        _grouped(context, value),
        _grouped(context, value ~/ 60),
      );
    }

    return ArkInformationPage(
      data: ArkInformationData(
        sections: [
          ArkInformationSectionData(
            title: l10n.infoServerSection,
            rows: [
              ArkInformationRowData(
                label: l10n.arkServer,
                displayValue: config.arkUrl.host,
                copyValue: config.arkUrl.toString(),
              ),
            ],
          ),
          // Not in the design: the chain providers carry the same
          // privacy exposure as the Ark server, so they stay visible.
          ArkInformationSectionData(
            title: l10n.infoChainSection,
            footer: l10n.privacy,
            rows: [
              ArkInformationRowData(
                label: l10n.primaryChainSource,
                displayValue: config.primaryEsploraUrl.host,
                copyValue: config.primaryEsploraUrl.toString(),
              ),
              if (config.fallbackEsploraUrl case final fallback?)
                ArkInformationRowData(
                  label: l10n.fallbackChainSource,
                  displayValue: fallback.host,
                  copyValue: fallback.toString(),
                ),
            ],
          ),
          ArkInformationSectionData(
            title: l10n.infoKeysSection,
            rows: [
              ArkInformationRowData(
                label: l10n.infoServerPublicKey,
                displayValue: info == null
                    ? l10n.unknown
                    : _shortKey(info.publicKey),
                copyValue: info?.publicKey,
              ),
            ],
          ),
          ArkInformationSectionData(
            title: l10n.infoLimitsSection,
            rows: [
              ArkInformationRowData(
                label: l10n.infoMinimumBoard,
                displayValue: sats(info?.minimumBoard),
              ),
              ArkInformationRowData(
                label: l10n.infoMaximumVtxo,
                displayValue: switch (info) {
                  null => l10n.unknown,
                  ArkServerInfo(maximumVtxo: final maximum?) => formatArkSats(
                    context,
                    maximum,
                  ),
                  ArkServerInfo() => l10n.infoNoLimit,
                },
              ),
              ArkInformationRowData(
                label: l10n.infoRequiredConfirmations,
                displayValue:
                    info?.boardConfirmations?.toString() ?? l10n.unknown,
              ),
            ],
          ),
          ArkInformationSectionData(
            title: l10n.infoTimingSection,
            rows: [
              ArkInformationRowData(
                label: l10n.infoVtxoLifetime,
                displayValue: blocks(info?.vtxoLifetimeBlocks),
              ),
              ArkInformationRowData(
                label: l10n.infoRoundInterval,
                displayValue: seconds(info?.roundIntervalSeconds),
              ),
              ArkInformationRowData(
                label: l10n.infoAutoRenew,
                displayValue: blocks(config.renewalThresholdBlocks),
              ),
            ],
          ),
        ],
      ),
      copy: ArkInformationCopy(
        arkInfo: l10n.arkInfo,
        backgroundNotice: l10n.backgroundNotice,
        copyLabel: l10n.copy,
        copied: l10n.copied,
      ),
      onBack: () => Navigator.pop(context),
    );
  }
}

String _shortKey(String key) => key.length <= 16
    ? key
    : '${key.substring(0, 6)}…${key.substring(key.length - 6)}';

String _grouped(BuildContext context, int value) =>
    NumberFormat.decimalPattern(Localizations.localeOf(context).toString())
        .format(value);
