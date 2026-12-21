import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/fund_flow.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullCopyField,
        BullDropdown,
        BullFadingLinearProgress,
        BullNotice,
        BullNoticeTone,
        BullPageShell,
        BullPickerItem,
        BullText,
        BullTextFormField,
        BullThemeX,
        BullTypographyX,
        BullUiLocalizations,
        Gap;
import 'package:exchange/exchange.dart';
import 'package:exchange/funding.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// COP pre-step: the paying bank and the amount. The sender name is the
/// account holder's, from the loaded account.
class FundCopInputView extends StatefulWidget {
  const FundCopInputView({
    super.key,
    required this.institutions,
    required this.senderName,
    required this.busy,
    required this.onEvent,
  });

  final List<FundingInstitution> institutions;
  final String senderName;
  final bool busy;
  final void Function(FundFlowEvent event) onEvent;

  @override
  State<FundCopInputView> createState() => _FundCopInputViewState();
}

class _FundCopInputViewState extends State<FundCopInputView> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _amountNode = FocusNode();
  FundingInstitution? _institution;

  @override
  void dispose() {
    _amountController.dispose();
    _amountNode.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final institution = _institution;
    final amount = CopAmount.parse(_amountController.text);
    if (institution == null || amount == null) return;
    widget.onEvent(FundCopSubmitted(institution, amount));
  }

  Widget _label(BuildContext context, String text) => BullText(
    text,
    style: context.bullType.caption,
    color: context.bull.textMuted,
  );

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: BullPageShell(
        title: context.loc.fundExchangeBankTransfer,
        onBack: () => widget.onEvent(const FundBackPressed()),
        progress: BullFadingLinearProgress(
          height: 3,
          trigger: widget.busy,
          backgroundColor: context.bull.background,
          foregroundColor: context.bull.primary,
        ),
        footer: BullButton.primary(
          label: context.loc.fundExchangeCopGeneratePaymentLink,
          uppercase: true,
          onPressed: (widget.busy || _institution == null) ? null : _submit,
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullNotice(
              body: context.loc.fundExchangeCopDailyLimitWarning,
              tone: BullNoticeTone.warning,
            ),
            const Gap(24.0),
            _label(context, context.loc.fundExchangeCopSenderName),
            const Gap(8.0),
            BullCopyField(
              text: widget.senderName,
              copiedMessage: BullUiLocalizations.of(context).copiedToClipboard,
              backgroundColor: context.bull.cardBackground,
            ),
            const Gap(24.0),
            _label(context, context.loc.fundExchangeCopIssuingBank),
            const Gap(8.0),
            BullDropdown<FundingInstitution>(
              value: _institution,
              onChanged: (value) => setState(() => _institution = value),
              validator: (value) => value == null
                  ? context.loc.fundExchangeCopSelectBankError
                  : null,
              items: [
                for (final institution in widget.institutions)
                  BullPickerItem(value: institution, label: institution.name),
              ],
            ),
            const Gap(24.0),
            _label(context, context.loc.fundExchangeCopAmount),
            const Gap(8.0),
            BullTextFormField(
              controller: _amountController,
              focusNode: _amountNode,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              suffix: IconButton(
                tooltip: MaterialLocalizations.of(context).pasteButtonLabel,
                onPressed: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (data?.text case final text?) {
                    _amountController.text = text.replaceAll(
                      RegExp(r'[^0-9]'),
                      '',
                    );
                  }
                },
                icon: const Icon(Icons.content_paste, size: 20),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return context.loc.fundExchangeCopEnterAmountError;
                }
                if (CopAmount.parse(value) == null) {
                  return context.loc.fundExchangeCopValidAmountError;
                }
                return null;
              },
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
    );
  }
}
