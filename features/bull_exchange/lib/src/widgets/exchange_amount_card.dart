import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountInputFormatter, BullShapesX, BullTypographyX, Gap;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The amount card of the buy and sell entries: the amount in [code] with
/// [decimals], the switch to [alternateCode] and Max. The switch is the whole
/// row, icon and unit, so it is easy to hit and named for assistive
/// technology.
class ExchangeAmountCard extends StatelessWidget {
  const ExchangeAmountCard({
    super.key,
    required this.title,
    required this.controller,
    required this.focusNode,
    required this.code,
    required this.decimals,
    this.alternateCode,
    this.switchLabel,
    this.onSwitch,
    this.maxLabel,
    this.onMax,
  });

  final String title;
  final TextEditingController controller;
  final FocusNode focusNode;

  /// The unit the amount is typed in.
  final String code;
  final int decimals;

  /// The unit the switch goes to, shown beside its icon.
  final String? alternateCode;

  /// What the switch does, for assistive technology.
  final String? switchLabel;
  final VoidCallback? onSwitch;

  final String? maxLabel;

  /// Null hides Max.
  final VoidCallback? onMax;

  @override
  Widget build(BuildContext context) {
    final alternate = alternateCode;
    final toggle = onSwitch;
    final max = onMax;
    final maxText = maxLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.bullType.body),
        const Gap(4),
        Card(
          // The field, the switch and Max are each their own control.
          semanticContainer: false,
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.bullShapes.input),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: controller,
                          focusNode: focusNode,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            BullAmountInputFormatter(
                              code,
                              maxDecimals: decimals,
                            ),
                          ],
                          style: context.bullType.headline.copyWith(
                            color: context.appColors.primary,
                          ),
                          decoration: InputDecoration(
                            hintText: NumberFormat.decimalPatternDigits(
                              decimalDigits: decimals,
                            ).format(0),
                            hintStyle: context.bullType.headline.copyWith(
                              color: context.appColors.onSurfaceVariant,
                            ),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      const Gap(8),
                      Text(
                        code,
                        style: context.bullType.headline.copyWith(
                          color: context.appColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Gap(8),
                Row(
                  children: [
                    if (alternate != null && toggle != null)
                      Semantics(
                        button: true,
                        label: switchLabel,
                        // The name replaces the icon and unit; the tap
                        // stays reachable to assistive technology.
                        onTap: toggle,
                        excludeSemantics: switchLabel != null,
                        child: InkWell(
                          onTap: toggle,
                          borderRadius: BorderRadius.circular(
                            context.bullShapes.input,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: 48,
                              minWidth: 48,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.swap_vert,
                                    color: context.appColors.outline,
                                  ),
                                  const Gap(8),
                                  Text(
                                    alternate,
                                    style: context.bullType.body.copyWith(
                                      color: context.appColors.outline,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    if (max != null && maxText != null)
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        onPressed: max,
                        child: Text(
                          maxText,
                          style: context.bullType.body.copyWith(
                            color: context.appColors.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
