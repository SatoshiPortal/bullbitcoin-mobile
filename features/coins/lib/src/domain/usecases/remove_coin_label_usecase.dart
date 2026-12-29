import 'package:coins/src/domain/coins_failure.dart';
import 'package:coins/src/domain/repositories/wallet_utxo_repository.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// Takes a private label off the chosen coins of a wallet.
class RemoveCoinLabelUsecase {
  RemoveCoinLabelUsecase({required this._walletUtxoRepository});

  final WalletUtxoRepository _walletUtxoRepository;

  @useResult
  Future<Result<void, CoinsFailure>> execute({
    required List<Outpoint> outpoints,
    required String label,
  }) => _walletUtxoRepository.removeOutputLabel(
    outpoints: outpoints,
    label: label,
  );
}
