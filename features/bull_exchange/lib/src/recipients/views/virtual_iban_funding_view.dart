import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/presentation/virtual_iban_onboarding_cubit.dart';
import 'package:bull_exchange/src/recipients/views/virtual_iban_onboarding_view.dart';
import 'package:bull_exchange/src/recipients/recipients_scope.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Deposit details of the user's virtual IBAN, after creating it when needed.
/// [onUseRegularSepa] lets the user fund through regular SEPA instead, and
/// [onDone] leaves the funding flow, [onBack] goes back in it.
class VirtualIbanFundingView extends StatelessWidget {
  const VirtualIbanFundingView({
    super.key,
    required this.onUseRegularSepa,
    required this.onDone,
    required this.onBack,
  });

  final VoidCallback onUseRegularSepa;
  final VoidCallback onDone;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) =>
          RecipientsScope.read(context).createVirtualIbanCubit()..start(),
      child: VirtualIbanFundingBody(
        onUseRegularSepa: onUseRegularSepa,
        onDone: onDone,
        onBack: onBack,
      ),
    );
  }
}

class VirtualIbanFundingBody extends StatefulWidget {
  const VirtualIbanFundingBody({
    super.key,
    required this.onUseRegularSepa,
    required this.onDone,
    required this.onBack,
  });

  final VoidCallback onUseRegularSepa;
  final VoidCallback onDone;
  final VoidCallback onBack;

  @override
  State<VirtualIbanFundingBody> createState() => _VirtualIbanFundingBodyState();
}

class _VirtualIbanFundingBodyState extends State<VirtualIbanFundingBody> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    return BlocListener<VirtualIbanOnboardingCubit, VirtualIbanOnboardingState>(
      // An account that was already active needs no onboarding.
      listenWhen: (previous, current) =>
          previous.step == VirtualIbanOnboardingStep.loading &&
          current.step == VirtualIbanOnboardingStep.active,
      listener: (_, _) => setState(() => _showDetails = true),
      child:
          BlocBuilder<VirtualIbanOnboardingCubit, VirtualIbanOnboardingState>(
            buildWhen: (previous, current) =>
                previous.virtualIban != current.virtualIban ||
                previous.accountOwnerName != current.accountOwnerName,
            builder: (context, state) {
              final virtualIban = state.virtualIban;
              if (_showDetails && virtualIban != null) {
                return _VirtualIbanDetails(
                  virtualIban: virtualIban,
                  accountOwnerName: state.accountOwnerName ?? '',
                  onDone: widget.onDone,
                  onBack: widget.onBack,
                );
              }
              return VirtualIbanOnboardingBody(
                purpose: VirtualIbanOnboardingPurpose.funding,
                onActivated: () => setState(() => _showDetails = true),
                onUseRegularSepa: widget.onUseRegularSepa,
                onBack: widget.onBack,
              );
            },
          ),
    );
  }
}

class _VirtualIbanDetails extends StatelessWidget {
  const _VirtualIbanDetails({
    required this.virtualIban,
    required this.accountOwnerName,
    required this.onDone,
    required this.onBack,
  });

  final ActiveVirtualIban virtualIban;
  final String accountOwnerName;
  final VoidCallback onDone;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final copied = context.loc.recipientsVirtualIbanCopied;

    return BullScaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            BullTopBar(
              title: context.loc.recipientsTypeConfidentialSepa,
              onBack: onBack,
            ),
            Expanded(
              child: BullScrollableColumn(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                crossAxisAlignment: .stretch,
                children: [
                  BullText(
                    context.loc.recipientsVirtualIbanDetailsDescription,
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    color: colors.text,
                  ),
                  const Gap(16),
                  BullNotice(
                    title: context.loc.recipientsVirtualIbanNameWarningTitle,
                    body:
                        context.loc.recipientsVirtualIbanNameWarningDescription,
                    tone: BullNoticeTone.warning,
                  ),
                  const Gap(24),
                  BullDetailsTable(
                    items: [
                      _copyRow(
                        context.loc.recipientsVirtualIbanIbanLabel,
                        virtualIban.iban,
                        copied,
                      ),
                      _copyRow(
                        context.loc.recipientsVirtualIbanRecipientName,
                        accountOwnerName,
                        copied,
                      ),
                      _copyRow(
                        context.loc.recipientsVirtualIbanBankAddress,
                        virtualIban.bankAddress,
                        copied,
                      ),
                      if (virtualIban.ibanCountry case final country?)
                        BullDetailsTableItem(
                          label: context.loc.recipientsVirtualIbanCountry,
                          displayValue: country,
                        ),
                      _copyRow(
                        context.loc.recipientsVirtualIbanBic,
                        virtualIban.bicCode,
                        copied,
                      ),
                    ],
                  ),
                  const Gap(12),
                  BullText(
                    context.loc.recipientsVirtualIbanBankAddressHelp,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                    ),
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: BullButton.primary(
                uppercase: true,
                label: context.loc.recipientsVirtualIbanDone,
                onPressed: onDone,
              ),
            ),
          ],
        ),
      ),
    );
  }

  BullDetailsTableItem _copyRow(String label, String value, String copied) =>
      BullDetailsTableItem(
        label: label,
        displayWidget: Builder(
          builder: (context) => BullCopyValue(
            value: value,
            copyLabel: context.loc.copyDialogButton,
            textAlign: TextAlign.end,
            semanticsLabel: label,
            copiedMessage: copied,
          ),
        ),
      );
}
