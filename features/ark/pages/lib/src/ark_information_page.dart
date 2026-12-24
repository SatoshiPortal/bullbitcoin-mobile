import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import '../generated/l10n/ark_localizations.dart';
import 'ark_amount_text.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

/// Roughly one bitcoin block every ten minutes.
const _blocksPerDay = 144;

final class ArkInformationData {
  final Uri arkUrl;
  final Uri primaryEsploraUrl;
  final Uri? fallbackEsploraUrl;
  final bool hasServerInfo;
  final String? serverPublicKey;
  final BigInt? minimumBoardSats;
  final BigInt? maximumVtxoSats;
  final int? boardConfirmations;
  final int? vtxoLifetimeBlocks;
  final int? roundIntervalSeconds;
  final int renewalThresholdBlocks;

  const ArkInformationData({
    required this.arkUrl,
    required this.primaryEsploraUrl,
    this.fallbackEsploraUrl,
    required this.hasServerInfo,
    this.serverPublicKey,
    this.minimumBoardSats,
    this.maximumVtxoSats,
    this.boardConfirmations,
    this.vtxoLifetimeBlocks,
    this.roundIntervalSeconds,
    required this.renewalThresholdBlocks,
  });
}

class ArkInformationPage extends StatelessWidget {
  final ArkInformationData data;
  final VoidCallback onBack;

  const ArkInformationPage({
    super.key,
    required this.data,
    required this.onBack,
  });

  BullDetailsTableItem _item(
    BuildContext context,
    ArkLocalizations loc, {
    required String label,
    required String displayValue,
    String? copyValue,
  }) {
    if (copyValue == null) {
      return BullDetailsTableItem(label: label, displayValue: displayValue);
    }
    return BullDetailsTableItem(
      label: label,
      displayWidget: BullTextLink(
        text: displayValue,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $displayValue',
        copyValue: copyValue,
        copiedMessage: loc.arkCopied,
        onLongPressHint: loc.arkCopy,
        onTap: () => BullIdentifierSheet.show(
          context,
          title: label,
          value: copyValue,
          copyLabel: loc.arkCopy,
          copiedMessage: loc.arkCopied,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final locale = Localizations.localeOf(context).toString();
    String sats(BigInt? amount) => amount == null
        ? loc.arkUnknown
        : loc.arkWalletBalance(arkSatsMagnitude(context, amount));
    String grouped(int value) =>
        bullSatsMagnitude(value, BitcoinUnit.sats, locale);
    String blocks(int? count) {
      if (count == null) return loc.arkUnknown;
      final days = (count / _blocksPerDay).round();
      if (days < 1) return loc.infoBlocks(count);
      return loc.infoBlocksDays(grouped(count), days);
    }

    String seconds(int? value) {
      if (value == null) return loc.arkUnknown;
      if (value < 60 || value % 60 != 0) {
        return loc.arkInfoSeconds(grouped(value));
      }
      return loc.arkInfoSecondsMinutes(grouped(value), grouped(value ~/ 60));
    }

    final publicKey = data.serverPublicKey;
    final maximumVtxo = data.maximumVtxoSats;

    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: loc.arkInfo, onBack: () => onBack()),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.page,
                  BullSpacing.zero,
                  BullSpacing.page,
                  BullSpacing.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Section(
                      title: loc.arkInfoServerSection,
                      items: [
                        _item(
                          context,
                          loc,
                          label: loc.arkServer,
                          displayValue: data.arkUrl.host,
                          copyValue: data.arkUrl.toString(),
                        ),
                      ],
                    ),
                    // Not in the design: the chain providers carry the same
                    // privacy exposure as the Ark server, so they stay visible.
                    _Section(
                      title: loc.arkInfoChainSection,
                      footer: loc.arkPrivacy,
                      items: [
                        _item(
                          context,
                          loc,
                          label: loc.arkPrimaryChainSource,
                          displayValue: data.primaryEsploraUrl.host,
                          copyValue: data.primaryEsploraUrl.toString(),
                        ),
                        if (data.fallbackEsploraUrl case final fallback?)
                          _item(
                            context,
                            loc,
                            label: loc.arkFallbackChainSource,
                            displayValue: fallback.host,
                            copyValue: fallback.toString(),
                          ),
                      ],
                    ),
                    _Section(
                      title: loc.arkInfoKeysSection,
                      items: [
                        _item(
                          context,
                          loc,
                          label: loc.arkInfoServerPublicKey,
                          displayValue: !data.hasServerInfo || publicKey == null
                              ? loc.arkUnknown
                              : _shortKey(publicKey),
                          copyValue: data.hasServerInfo ? publicKey : null,
                        ),
                      ],
                    ),
                    _Section(
                      title: loc.arkInfoLimitsSection,
                      items: [
                        _item(
                          context,
                          loc,
                          label: loc.arkInfoMinimumBoard,
                          displayValue: sats(data.minimumBoardSats),
                        ),
                        _item(
                          context,
                          loc,
                          label: loc.arkInfoMaximumVtxo,
                          displayValue: !data.hasServerInfo
                              ? loc.arkUnknown
                              : maximumVtxo != null
                              ? sats(maximumVtxo)
                              : loc.arkInfoNoLimit,
                        ),
                        _item(
                          context,
                          loc,
                          label: loc.arkInfoRequiredConfirmations,
                          displayValue:
                              data.boardConfirmations?.toString() ??
                              loc.arkUnknown,
                        ),
                      ],
                    ),
                    _Section(
                      title: loc.arkInfoTimingSection,
                      items: [
                        _item(
                          context,
                          loc,
                          label: loc.arkInfoVtxoLifetime,
                          displayValue: blocks(data.vtxoLifetimeBlocks),
                        ),
                        _item(
                          context,
                          loc,
                          label: loc.arkInfoRoundInterval,
                          displayValue: seconds(data.roundIntervalSeconds),
                        ),
                        _item(
                          context,
                          loc,
                          label: loc.arkInfoAutoRenew,
                          displayValue: blocks(data.renewalThresholdBlocks),
                        ),
                      ],
                    ),
                    const Gap(BullSpacing.md),
                    BullText(
                      loc.arkBackgroundNotice,
                      role: BullTextRole.caption,
                      color: context.bull.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _shortKey(String key) => key.length <= 16
    ? key
    : '${key.substring(0, 6)}…${key.substring(key.length - 6)}';

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.md, bottom: BullSpacing.xs),
    child: BullSectionHeader(title: title),
  );
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> items;
  final String? footer;

  const _Section({required this.title, required this.items, this.footer});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SectionTitle(title),
      BullDetailsTable(framed: false, items: items),
      if (footer case final text?)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.md,
            BullSpacing.xs,
            BullSpacing.md,
            BullSpacing.zero,
          ),
          child: BullText(
            text,
            role: BullTextRole.caption,
            color: context.bull.textMuted,
          ),
        ),
    ],
  );
}
