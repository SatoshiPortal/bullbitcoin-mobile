import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show
        BullFieldAction,
        BullIcons,
        BullShimmerLine,
        BullSnackBar,
        BullSpacing,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

/// One detail to copy into the user's bank (prototype `ex-sepa`): its step
/// [number], what it is, its value and Copy.
class FundExchangeDetail extends StatelessWidget {
  const FundExchangeDetail({
    super.key,
    required this.label,
    this.number,
    this.helpText,
    this.value,
  });

  final String label;
  final int? number;
  final String? helpText;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final helpText = this.helpText;
    final value = this.value;
    final step = number;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (step != null) ...[
            SizedBox(
              width: BullSpacing.lg,
              child: Text(
                '$step',
                style: context.bullType.body.copyWith(
                  color: context.bull.textMuted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: context.bullType.caption.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
                const Gap(BullSpacing.xxs),
                if (value != null)
                  SelectableText(
                    value,
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else
                  const BullShimmerLine(),
                if (helpText != null) ...[
                  const Gap(BullSpacing.xxs),
                  Text(
                    helpText,
                    style: context.bullType.caption.copyWith(
                      color: context.bull.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          BullFieldAction(
            label: MaterialLocalizations.of(context).copyButtonLabel,
            icon: BullIcons.contentCopy,
            onPressed: value == null
                ? null
                : () {
                    unawaited(Clipboard.setData(ClipboardData(text: value)));
                    BullSnackBar.show(
                      context,
                      message: ExchangeLocalizations.of(context)
                          .copiedToClipboard,
                    );
                  },
          ),
        ],
      ),
    );
  }
}
