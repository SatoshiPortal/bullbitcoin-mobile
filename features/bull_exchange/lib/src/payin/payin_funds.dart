import 'package:exchange/steps.dart';
import 'package:meta/meta.dart';

/// How long an app wallet's coins are waited for before going on without
/// them.
const payinFundsTimeout = Duration(seconds: 10);

/// What the amount step knows of the picked app wallet's funds: Continue
/// reads them before the order, so an order the wallet cannot pay is caught
/// on the amount and not after the order is placed.
@immutable
sealed class PayinFunds {
  const PayinFunds();
}

final class PayinFundsNotChecked extends PayinFunds {
  const PayinFundsNotChecked();

  @override
  bool operator ==(Object other) => other is PayinFundsNotChecked;

  @override
  int get hashCode => (PayinFundsNotChecked).hashCode;
}

/// Continue was pressed with [amount]: the wallet is being read.
final class PayinFundsChecking extends PayinFunds {
  final EnteredAmount amount;

  const PayinFundsChecking(this.amount);

  @override
  bool operator ==(Object other) =>
      other is PayinFundsChecking && other.amount == amount;

  @override
  int get hashCode => Object.hash(PayinFundsChecking, amount);
}

/// The wallet can't pay the amount and a fee: Max would sell
/// [availableSats]; null when no max can be named (the fee reserve takes
/// everything, or the fee rate is unknown).
final class PayinFundsShort extends PayinFunds {
  final int? availableSats;

  const PayinFundsShort(this.availableSats);

  @override
  bool operator ==(Object other) =>
      other is PayinFundsShort && other.availableSats == availableSats;

  @override
  int get hashCode => Object.hash(PayinFundsShort, availableSats);
}
