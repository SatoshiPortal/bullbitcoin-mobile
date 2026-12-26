import 'package:bull_ui/bull_ui.dart';
import 'package:intl/intl.dart';

import 'ark_amount_text.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;
import 'ark_vtxos_page.dart';

const _blocksPerDay = 144;

final class ArkVtxoDetailsData {
  final String id;
  final String? anchor;
  final BigInt sats;
  final bool hidden;
  final ArkVtxoDetailTone tone;
  final ArkVtxoStateKind state;
  final bool renewing;
  final int expiryHeight;
  final int? blocksLeft;
  final int renewalThresholdBlocks;
  final DateTime? createdAt;
  final ArkVtxoWarningKind? warning;
  final bool canRenew;

  /// The server did not run the refresh scheduled for this VTXO.
  final bool refreshMissed;

  /// Whether enough co-signers signed the refresh; null when there is nothing to confirm.
  final ArkVtxoCosigners? cosigners;

  /// Opens the system share sheet for the VTXO id, or null when unavailable.
  final VoidCallback? onShareId;

  /// Opens the system share sheet for the anchor point, or null.
  final VoidCallback? onShareAnchor;

  /// Opens the anchor transaction in the explorer, or null when unsupported.
  final VoidCallback? onAnchorExplorer;

  const ArkVtxoDetailsData({
    required this.id,
    required this.anchor,
    required this.sats,
    required this.hidden,
    required this.tone,
    required this.state,
    required this.renewing,
    required this.expiryHeight,
    required this.blocksLeft,
    required this.renewalThresholdBlocks,
    required this.createdAt,
    required this.warning,
    required this.canRenew,
    this.refreshMissed = false,
    this.cosigners,
    this.onShareId,
    this.onShareAnchor,
    this.onAnchorExplorer,
  });
}

class ArkVtxoDetailsPage extends StatelessWidget {
  final ArkVtxoDetailsData data;
  final VoidCallback onBack;
  final VoidCallback? onRenew;

  const ArkVtxoDetailsPage({
    super.key,
    required this.data,
    required this.onBack,
    required this.onRenew,
  });

  String _short(String value) => value.length <= 20
      ? value
      : '${value.substring(0, 8)}…${value.substring(value.length - 6)}';

  BullDetailsTableItem _row(
    BuildContext context, {
    required String label,
    required String value,
    String? copyValue,
    String copiedMessage = '',
    VoidCallback? onShare,
    VoidCallback? onExplorer,
  }) {
    if (copyValue == null) {
      return BullDetailsTableItem(label: label, displayValue: value);
    }
    final loc = arkLocalizationsOf(context);
    return BullDetailsTableItem(
      label: label,
      displayWidget: BullTextLink(
        text: value,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $value',
        copyValue: copyValue,
        copiedMessage: copiedMessage,
        onLongPressHint: loc.arkCopy,
        onTap: () => BullIdentifierSheet.show(
          context,
          title: label,
          value: copyValue,
          copyLabel: loc.arkCopy,
          copiedMessage: copiedMessage,
          shareLabel: onShare == null ? null : loc.arkDetailsShare,
          onShare: onShare,
          explorerLabel: onExplorer == null
              ? null
              : loc.arkDetailsViewInExplorer,
          onExplorer: onExplorer,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final colors = context.bull;
    final statusColor = switch (data.tone) {
      ArkVtxoDetailTone.expired => colors.error,
      ArkVtxoDetailTone.expiring => colors.warning,
      ArkVtxoDetailTone.locked => colors.textMuted,
      ArkVtxoDetailTone.active => colors.text,
      ArkVtxoDetailTone.other => colors.textMuted,
    };
    final blocks = data.blocksLeft;
    final headline = switch (data.tone) {
      ArkVtxoDetailTone.locked => loc.arkVtxosLocked,
      ArkVtxoDetailTone.expiring => loc.arkVtxosExpiring,
      ArkVtxoDetailTone.expired => loc.arkVtxosExpired,
      ArkVtxoDetailTone.active when blocks != null => loc.arkVtxosExpiresIn(
        arkVtxoAboutBlocks(loc, blocks),
      ),
      ArkVtxoDetailTone.active ||
      ArkVtxoDetailTone.other => arkVtxoStateLabel(loc, data.state),
    };
    final note = switch (data.tone) {
      _ when data.renewing => null,
      ArkVtxoDetailTone.expiring => loc.arkVtxosRenewNoteDue(
        data.renewalThresholdBlocks.toString(),
      ),
      ArkVtxoDetailTone.active => loc.vtxosRenewNote(
        (data.renewalThresholdBlocks / _blocksPerDay).ceil().clamp(1, 365),
      ),
      ArkVtxoDetailTone.expired => loc.arkVtxosExpiredNote,
      ArkVtxoDetailTone.locked => loc.arkVtxosLockedNote,
      ArkVtxoDetailTone.other => null,
    };
    final noteWarning =
        data.tone == ArkVtxoDetailTone.expiring ||
        data.tone == ArkVtxoDetailTone.expired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTopBar(title: loc.arkVtxoDetails, onBack: onBack),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.xxs,
              BullSpacing.page,
              BullSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (arkVtxoWarningLabel(loc, data.warning)
                    case final message?) ...[
                  BullText(
                    message,
                    role: BullTextRole.label,
                    color: context.bull.textMuted,
                  ),
                  const Gap(BullSpacing.sm),
                ],
                const Gap(BullSpacing.sm),
                BullText(
                  arkObservedSatsText(context, data.sats, hidden: data.hidden),
                  role: BullTextRole.display,
                ),
                const Gap(BullSpacing.xxs),
                BullText(headline, role: BullTextRole.body, color: statusColor),
                const Gap(BullSpacing.lg),
                BullDetailsTable(
                  framed: false,
                  items: [
                    _row(
                      context,
                      label: loc.arkState,
                      value: data.tone == ArkVtxoDetailTone.expired
                          ? loc.arkVtxosExpired
                          : data.renewing
                          ? loc.arkLockedState
                          : arkVtxoStateLabel(loc, data.state),
                    ),
                    _row(
                      context,
                      label: loc.arkVtxosExpires,
                      value: loc.arkVtxosBlockHeight(
                        data.expiryHeight.toString(),
                      ),
                    ),
                    _row(
                      context,
                      label: loc.arkVtxosBlocksLeft,
                      value: switch (blocks) {
                        null => loc.arkUnknown,
                        <= 0 => '0',
                        final left => loc.arkVtxosBlocksLeftValue(
                          left.toString(),
                          arkVtxoAboutBlocks(loc, left),
                        ),
                      },
                    ),
                    if (data.cosigners case final cosigners?)
                      _row(
                        context,
                        label: loc.arkCosigners,
                        value: switch (cosigners) {
                          ArkVtxoCosigners.awaiting => loc.arkCosignersAwaiting,
                          ArkVtxoCosigners.met => loc.arkCosignersMet,
                          ArkVtxoCosigners.unmet => loc.arkCosignersUnmet,
                          ArkVtxoCosigners.invalid => loc.arkCosignersInvalid,
                        },
                      ),
                    if (data.createdAt case final created?)
                      _row(
                        context,
                        label: loc.arkVtxoCreated,
                        value: DateFormat.yMMMMd(
                          Localizations.localeOf(context).toString(),
                        ).add_jm().format(created.toLocal()),
                      ),
                    _row(
                      context,
                      label: loc.arkVtxosId,
                      value: _short(data.id),
                      copyValue: data.id,
                      copiedMessage: loc.arkVtxosIdCopied,
                      onShare: data.onShareId,
                    ),
                    _row(
                      context,
                      label: loc.arkVtxosAnchorPoint,
                      value: switch (data.anchor) {
                        final anchor? => _short(anchor),
                        null => loc.arkUnknown,
                      },
                      copyValue: data.anchor,
                      copiedMessage: loc.arkVtxosAnchorCopied,
                      onShare: data.onShareAnchor,
                      onExplorer: data.onAnchorExplorer,
                    ),
                  ],
                ),
                for (final warning in [
                  if (data.refreshMissed && !data.renewing)
                    loc.arkRefreshMissed,
                  if (data.cosigners != null &&
                      data.cosigners != ArkVtxoCosigners.met)
                    loc.arkCosignersNote,
                ]) ...[
                  const Gap(BullSpacing.md),
                  BullNotice(body: warning, tone: BullNoticeTone.warning),
                ],
                if (note != null) ...[
                  const Gap(BullSpacing.md),
                  if (noteWarning)
                    BullNotice(
                      body: note,
                      tone: data.tone == ArkVtxoDetailTone.expired
                          ? BullNoticeTone.error
                          : BullNoticeTone.warning,
                    )
                  else
                    BullText(
                      note,
                      role: BullTextRole.label,
                      color: context.bull.textMuted,
                    ),
                ],
              ],
            ),
          ),
        ),
        if (data.canRenew)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.sm,
              BullSpacing.page,
              BullSpacing.md,
            ),
            child: BullButton.primary(
              label: loc.arkVtxosRenew,
              uppercase: true,
              onPressed: onRenew,
            ),
          ),
      ],
    );
  }
}

enum ArkVtxoCosigners { awaiting, met, unmet, invalid }

enum ArkVtxoDetailTone { active, expiring, expired, locked, other }
