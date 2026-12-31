import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'ark_amount_text.dart';
import 'ark_fiat.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

enum ArkBoardAmountIssue { invalid, insufficient }

final class ArkBoardAmountData {
  final BigInt? availableSats;
  final bool hidden;
  final String input;
  final ArkBoardAmountIssue? issue;
  final String? amountError;
  final int? minimumSats;
  final String? failure;
  final bool minimumMissed;
  final bool busy;
  final bool inputDisabled;
  final bool unavailable;

  const ArkBoardAmountData({
    required this.availableSats,
    required this.hidden,
    required this.input,
    required this.issue,
    required this.amountError,
    required this.minimumSats,
    required this.failure,
    required this.minimumMissed,
    required this.busy,
    required this.inputDisabled,
    required this.unavailable,
  });
}

class ArkBoardAmountPage extends StatefulWidget {
  final ArkBoardAmountData data;
  final ArkFiat? fiat;
  final VoidCallback onBack;
  final VoidCallback? onContinue;
  final ValueChanged<String> onEdit;

  const ArkBoardAmountPage({
    super.key,
    required this.data,
    required this.fiat,
    required this.onBack,
    required this.onContinue,
    required this.onEdit,
  });

  @override
  State<ArkBoardAmountPage> createState() => _ArkBoardAmountPageState();
}

final class _ArkBoardAmountPageState extends State<ArkBoardAmountPage> {
  late final _amount = TextEditingController(text: widget.data.input);
  final _scroll = ScrollController();
  bool _keyboard = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (keyboard && !_keyboard) {
      // The forward viewport may already be scrolled to the field. Start
      // the reversed keyboard viewport at its new leading edge.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _keyboard && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.minScrollExtent);
        }
      });
    }
    _keyboard = keyboard;
  }

  @override
  void didUpdateWidget(ArkBoardAmountPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final input = widget.data.input;
    if (input != oldWidget.data.input && input != _amount.text) {
      _amount.text = input;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ArkBoardAmountPage(:data, :fiat, :onBack, :onContinue, :onEdit) =
        widget;
    final loc = arkLocalizationsOf(context);
    final keyboard = _keyboard;
    final hasAmountError =
        data.issue != null || data.amountError != null || data.minimumMissed;
    final field = BullAmountInput(
      key: const ValueKey('ark-board-draft'),
      hero: true,
      canonicalUnit: BitcoinUnit.sats,
      amountController: _amount,
      readOnly: data.inputDisabled,
      hasError: hasAmountError,
      amountEquivalent: fiat?.text(context) ?? '',
      onEntryChanged: (entry) {
        if (entry.isEdit) onEdit(entry.sats?.toString() ?? '');
      },
    );
    final minimumText = switch (data.minimumSats) {
      final minimum? => loc.arkBoardMinimum(minimum),
      null => null,
    };
    return BullScaffold(
      backgroundColor: context.bull.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                top: BullSpacing.lg,
                bottom: BullSpacing.sm,
              ),
              child: BullTopBar(
                title: loc.arkBoardToArk,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(
                    loc.arkBoardToArk,
                    role: BullTextRole.subtitle,
                  ),
                ),
                onBack: onBack,
              ),
            ),
            Semantics(
              label: data.busy ? loc.arkLoading : null,
              liveRegion: data.busy,
              child: BullFadingLinearProgress(trigger: data.busy),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final padding = EdgeInsets.fromLTRB(
                    BullSpacing.md,
                    BullSpacing.xxs,
                    BullSpacing.md,
                    keyboard ? BullSpacing.xs : BullSpacing.lg,
                  );
                  return SingleChildScrollView(
                    controller: _scroll,
                    reverse: keyboard,
                    padding: padding,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight.isFinite
                            ? math.max(
                                0,
                                constraints.maxHeight - padding.vertical,
                              )
                            : 0,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              BullText(
                                loc.arkBoardIntro,
                                role: BullTextRole.body,
                                color: context.bull.textMuted,
                              ),
                              const Gap(BullSpacing.md),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: BullSpacing.md,
                                  vertical: BullSpacing.sm,
                                ),
                                decoration: BoxDecoration(
                                  color: context.bull.surface,
                                  borderRadius: BorderRadius.circular(
                                    context.bullShapes.card,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: BullText(
                                        loc.arkAvailableOnchain,
                                        role: BullTextRole.label,
                                        color: context.bull.textMuted,
                                      ),
                                    ),
                                    const Gap(BullSpacing.sm),
                                    Flexible(
                                      child: switch (data.availableSats) {
                                        final sats? when !data.hidden =>
                                          BullAmountText(
                                            amount: arkSatsMagnitude(
                                              context,
                                              sats,
                                            ),
                                            unit: BitcoinUnit.sats.code,
                                            style: context.bullType.subtitle,
                                            textAlign: TextAlign.end,
                                            semanticsLabel: arkSatsText(
                                              context,
                                              sats,
                                            ),
                                          ),
                                        _ => BullText(
                                          arkObservedSatsText(
                                            context,
                                            data.availableSats,
                                            hidden: data.hidden,
                                          ),
                                          role: BullTextRole.subtitle,
                                          textAlign: TextAlign.end,
                                        ),
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: keyboard
                                  ? BullSpacing.xs
                                  : BullSpacing.lg,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!keyboard) field,
                                const Gap(BullSpacing.xs),
                                Center(
                                  child: Semantics(
                                    label: loc.arkMaxAmount,
                                    button: true,
                                    enabled: false,
                                    excludeSemantics: true,
                                    child: BullText(
                                      loc.arkMaxAmount.toUpperCase(),
                                      role: BullTextRole.caption,
                                      fontWeight: FontWeight.w700,
                                      color: context.bull.textMuted,
                                    ),
                                  ),
                                ),
                                const Gap(BullSpacing.xs),
                                for (final (text, isError) in [
                                  if (switch (data.issue) {
                                        ArkBoardAmountIssue.invalid =>
                                          loc.arkBoardAmountInvalid,
                                        ArkBoardAmountIssue.insufficient =>
                                          loc.arkInsufficient,
                                        null => data.amountError,
                                      }
                                      case final error?)
                                    (error, true),
                                  if (minimumText != null)
                                    (minimumText, data.minimumMissed),
                                ])
                                  Semantics(
                                    liveRegion: isError,
                                    child: BullText(
                                      text,
                                      role: BullTextRole.caption,
                                      color: isError
                                          ? context.bull.error
                                          : context.bull.textMuted,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                // Like the app's forms: why it was refused, in red, no
                                // frame. The user may simply try again.
                                if (data.failure case final failure?) ...[
                                  const Gap(BullSpacing.md),
                                  Semantics(
                                    liveRegion: true,
                                    child: BullText(
                                      failure,
                                      role: BullTextRole.body,
                                      fontWeight: FontWeight.w500,
                                      color: context.bull.error,
                                      textAlign: TextAlign.center,
                                      maxLines: 5,
                                    ),
                                  ),
                                ],
                                if (data.unavailable) ...[
                                  const Gap(BullSpacing.md),
                                  BullText(
                                    loc.arkNativeUnavailable,
                                    role: BullTextRole.body,
                                    fontWeight: FontWeight.w500,
                                    color: context.bull.error,
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                                if (keyboard) field,
                              ],
                            ),
                          ),
                          const SizedBox.shrink(),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            BullPinnedActions.bar(
              actions: BullButton.primary(
                label: loc.arkContinueAction,
                uppercase: true,
                height: 56,
                onPressed: onContinue,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
