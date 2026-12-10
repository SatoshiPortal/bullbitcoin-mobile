import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAccelerateView extends StatelessWidget {
  final String confirmExpressWithdrawal;
  final String networkFeeExplanation;
  final String networkFees;
  final String estimatedFeeValue;
  final String networkFeeRate;
  final String confirmationTime;
  final String confirmationTimeValue;
  final String waitForFreeWithdrawal;
  final String confirmExpress;
  final String networkFee;
  final String estimatedFee;
  final String feeRate;
  final VoidCallback onBack;
  final VoidCallback onConfirm;
  final String? problem;
  final bool busy;

  const ExchangeAccelerateView({
    required this.confirmExpressWithdrawal,
    required this.networkFeeExplanation,
    required this.networkFees,
    required this.estimatedFeeValue,
    required this.networkFeeRate,
    required this.confirmationTime,
    required this.confirmationTimeValue,
    required this.waitForFreeWithdrawal,
    required this.confirmExpress,
    required this.networkFee,
    required this.estimatedFee,
    required this.feeRate,
    required this.onBack,
    required this.onConfirm,
    this.problem,
    this.busy = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // The route can be opened with nothing under it: Back is the
        // flow's event, never implied.
        automaticallyImplyLeading: false,
        leading: BackButton(onPressed: onBack),
        title: Text(confirmExpressWithdrawal),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Gap(16),
              Text(
                networkFeeExplanation,
                textAlign: TextAlign.center,
                style: context.bullType.body.copyWith(color: context.bull.text),
              ),
              const Gap(32),
              BullDetailsTable(
                items: [
                  BullDetailsTableItem(
                    label: networkFees,
                    displayValue: networkFee,
                  ),
                  BullDetailsTableItem(
                    label: estimatedFeeValue,
                    displayValue: estimatedFee,
                  ),
                  BullDetailsTableItem(
                    label: networkFeeRate,
                    displayValue: feeRate,
                  ),
                  BullDetailsTableItem(
                    label: confirmationTime,
                    displayValue: confirmationTimeValue,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (problem case final message?) ...[
                Text(
                  message,
                  style: context.bullType.body.copyWith(
                    color: context.bull.error,
                  ),
                  textAlign: TextAlign.center,
                ),
                const Gap(16),
              ],
              if (busy)
                const Center(child: BullLoader.small())
              else
                BullButton.secondary(
                  label: waitForFreeWithdrawal,
                  onPressed: onBack,
                ),
              const Gap(16),
              BullButton.primary(
                label: confirmExpress,
                onPressed: busy ? null : onConfirm,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
