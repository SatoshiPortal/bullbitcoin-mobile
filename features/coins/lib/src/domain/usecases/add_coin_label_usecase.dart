import 'package:coins/src/domain/coins_failure.dart';
import 'package:coins/src/domain/repositories/wallet_utxo_repository.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// Gives the chosen coins of a wallet one more private label.
class AddCoinLabelUsecase {
  AddCoinLabelUsecase({required this._walletUtxoRepository});

  final WalletUtxoRepository _walletUtxoRepository;

  @useResult
  Future<Result<void, CoinsFailure>> execute({
    required String walletId,
    required List<Outpoint> outpoints,
    required String label,
  }) => _walletUtxoRepository.addOutputLabel(
    walletId: walletId,
    outpoints: outpoints,
    label: label,
  );
}
