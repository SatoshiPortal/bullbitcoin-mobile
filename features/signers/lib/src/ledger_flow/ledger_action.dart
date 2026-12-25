import 'package:signers_pages/signers_pages.dart' show LedgerOperation;
import 'package:freezed_annotation/freezed_annotation.dart';

part 'ledger_action.freezed.dart';

@freezed
sealed class LedgerAction with _$LedgerAction {
  const factory LedgerAction.importWallet() = ImportWalletLedgerAction;
  const factory LedgerAction.signTransaction() = SignTransactionLedgerAction;
  const factory LedgerAction.verifyAddress() = VerifyAddressLedgerAction;

  const LedgerAction._();

  /// The operation the page words for the user.
  LedgerOperation get operation => when(
    importWallet: () => LedgerOperation.importWallet,
    signTransaction: () => LedgerOperation.signTransaction,
    verifyAddress: () => LedgerOperation.verifyAddress,
  );
}
