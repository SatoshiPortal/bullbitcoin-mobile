import 'package:signers_pages/signers_pages.dart' show BitBoxOperation;
import 'package:freezed_annotation/freezed_annotation.dart';

part 'bitbox_action.freezed.dart';

@freezed
sealed class BitBoxAction with _$BitBoxAction {
  const factory BitBoxAction.unlockDevice() = UnlockDeviceBitBoxAction;
  const factory BitBoxAction.pairDevice() = PairDeviceBitBoxAction;
  const factory BitBoxAction.importWallet() = ImportWalletBitBoxAction;
  const factory BitBoxAction.signTransaction() = SignTransactionBitBoxAction;
  const factory BitBoxAction.verifyAddress() = VerifyAddressBitBoxAction;

  const BitBoxAction._();

  /// The operation the page words for the user.
  BitBoxOperation get operation => when(
    unlockDevice: () => BitBoxOperation.unlockDevice,
    pairDevice: () => BitBoxOperation.pairDevice,
    importWallet: () => BitBoxOperation.importWallet,
    signTransaction: () => BitBoxOperation.signTransaction,
    verifyAddress: () => BitBoxOperation.verifyAddress,
  );
}
